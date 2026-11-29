import Observation
import SwiftUI

@MainActor @Observable final class ConnectLinkPresentation: Identifiable {
    let id = UUID()
    var link: ConnectLink?
    let name: String
    let host: String

    init(link: ConnectLink?) {
        self.link = link
        name = link?.name ?? ""
        host = link?.dashboardURL.host ?? ""
    }
}

struct ConnectLinkSheet: View {
    let presentation: ConnectLinkPresentation
    let authManager: AuthManager
    @Environment(\.dismiss) private var dismiss
    @State private var onboarding = OnboardingViewModel(entry: .addServer)
    @State private var server: URL?
    @State private var provisioner: HermexPushProvisioner?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var operation: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if presentation.link != nil || server != nil {
                    Text("Add \(presentation.name)?").font(.headline)
                    Text(presentation.host).foregroundStyle(.secondary)
                    if isWorking && provisioner == nil {
                        ProgressView(server == nil ? String(localized: "Signing in…") : String(localized: "Turning on notifications…"))
                    }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.secondary)
                    }
                    if let provisioner, server != nil {
                        OnboardingNotificationsView(provisioner: provisioner, finish: { dismiss() })
                    } else {
                        Button(errorMessage == nil ? String(localized: "Connect") : String(localized: "Retry")) {
                            operation = Task { await connect() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isWorking)
                    }
                } else {
                    Text("Invalid Connect link").font(.headline)
                    Text("Open a new Connect link from your server’s dashboard.")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isWorking)
        .onDisappear { operation?.cancel() }
    }

    @MainActor private func connect() async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false; operation = nil }
        if server == nil {
            guard await saveServer() else { return }
        }
        if let provisioner {
            await provisioner.pairAfterSignIn()
            guard !Task.isCancelled else { return }
            guard provisioner.signInPairingSucceeded else { return }
        }
        guard !Task.isCancelled else { return }
        dismiss()
    }

    @MainActor private func saveServer() async -> Bool {
        guard let link = presentation.link else { return false }
        guard let dashboard = await onboarding.connectDashboard(link, authManager: authManager) else {
            guard !Task.isCancelled else { return false }
            errorMessage = onboarding.errorMessage
            return false
        }
        guard !Task.isCancelled else { return false }
        let store = BotConnectionStore(keychain: authManager.keychain)
        do {
            guard let connection = try store.load(server: dashboard) else { throw HermexPushFailure.noConnection }
            if let webui = link.webui, let url = link.webuiURL {
                if authManager.servers.contains(where: { $0.id == url.absoluteString }) {
                    await authManager.configure(serverURLString: webui.url, password: webui.password)
                } else {
                    _ = await authManager.addServer(serverURLString: webui.url, password: webui.password)
                }
                guard !Task.isCancelled else { return false }
                guard authManager.lastErrorMessage == nil, authManager.state == .loggedIn(server: url) else {
                    errorMessage = authManager.lastErrorMessage ?? String(localized: "Couldn’t connect to the Web UI.")
                    return false
                }
                try store.save(connection, server: url)
                if let account = authManager.servers.first(where: { $0.id == url.absoluteString }) {
                    authManager.updateServerIdentity(account, displayName: link.name, initials: account.initials,
                                                     headerLogoColorHex: account.headerLogoColorHex)
                }
                server = url
            } else {
                server = dashboard
            }
            presentation.link = nil
            if let server {
                provisioner = HermexPushProvisioner(server: server, connection: connection)
            }
            authManager.moveOffer = nil
            return true
        } catch {
            errorMessage = String(localized: "Could not save sign-in details on this iPhone.")
            return false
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
            if provisioner.isWorking {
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
