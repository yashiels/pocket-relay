import Observation
import SwiftUI

@MainActor @Observable final class ConnectLinkPresentation: Identifiable {
    let id = UUID()
    let link: ConnectLink?

    init(link: ConnectLink?) { self.link = link }
}

struct ConnectLinkSheet: View {
    let presentation: ConnectLinkPresentation
    let authManager: AuthManager
    @Environment(\.dismiss) private var dismiss
    @State private var pairing: RelayPairing?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if let link = presentation.link {
                    if let pairing {
                        Text("Add \(pairing.hostName)?").font(.headline)
                        Text(link.server.host ?? "").foregroundStyle(.secondary)
                        Button("Connect") {
                            Task {
                                isWorking = true
                                defer { isWorking = false }
                                do {
                                    try await authManager.addRelayServer(link.server, pairing: pairing, kind: pairing.kind)
                                    dismiss()
                                } catch {
                                    errorMessage = String(localized: "Could not save sign-in details on this iPhone.")
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isWorking)
                    } else if isWorking {
                        ProgressView("Pairing…")
                    }
                    if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
                } else {
                    Text("Invalid pair link").font(.headline)
                    Text("Open a new pair link from your server’s dashboard.")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
        .task {
            guard let link = presentation.link, pairing == nil else { return }
            isWorking = true
            defer { isWorking = false }
            do {
                let result = try await link.redeem(label: UIDevice.current.name)
                guard !Task.isCancelled else { return }
                pairing = result
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = String(localized: "Couldn’t pair. The host may be offline or the code may have expired. Open a new pair link and try again.")
            }
        }
    }
}

struct OnboardingNotificationsView: View {
    let provisioner: HermexPushProvisioner
    let finish: () -> Void
    @State private var operation: Task<Void, Never>?
    @State private var deferred = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let message = provisioner.setupUnavailableMessage {
                Text(message).foregroundStyle(.secondary)
                Button("Done", action: finish)
            } else if provisioner.isWorking {
                ProgressView("Turning on notifications…")
            } else if !provisioner.signInPairingSucceeded {
                Text("Notifications not set up").font(.headline)
                if provisioner.needsSetupConfirmation {
                    Button("Turn on notifications") { run(confirmed: true) }
                        .buttonStyle(.borderedProminent)
                    Text("If this host is not set up yet, Pocket Relay installs the hermex-push plugin on it and restarts its gateway, interrupting work running there. A host that is already set up is only paired. Nothing happens until you tap this.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if deferred {
                        Button("Done", action: finish)
                    } else {
                        Button("Not now") { deferred = true }
                    }
                } else {
                    if let failure = provisioner.failure { Text(failure.message).foregroundStyle(.secondary) }
                    if provisioner.notificationsOff {
                        Text("Allow notifications for Pocket Relay in iOS Settings, then retry.")
                            .foregroundStyle(.secondary)
                    }
                    Button("Retry") { run(confirmed: false) }
                    Button("Not now", action: finish)
                }
            }
        }
        .onDisappear { operation?.cancel() }
    }

    private func run(confirmed: Bool) {
        operation = Task {
            if confirmed { await provisioner.enable() } else { await provisioner.pairAfterSignIn() }
            if !Task.isCancelled, provisioner.signInPairingSucceeded { finish() }
        }
    }
}
