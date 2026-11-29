import SwiftUI

struct ConnectLinkPresentation: Identifiable {
    let id = UUID()
    let link: ConnectLink?
}

struct ConnectLinkSheet: View {
    let link: ConnectLink?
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
                if let link {
                    Text("Add \(link.name)?").font(.headline)
                    Text(link.dashboardURL.host ?? "").foregroundStyle(.secondary)
                    if isWorking {
                        ProgressView(server == nil ? String(localized: "Signing in…") : String(localized: "Pairing push…"))
                    }
                    if let errorMessage {
                        if server != nil && link.push { Text("Push not set up").font(.headline) }
                        Text(errorMessage).foregroundStyle(.secondary)
                    }
                    Button(errorMessage == nil ? String(localized: "Connect") : String(localized: "Retry")) {
                        operation = Task { await connect(link) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isWorking)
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
        .presentationDetents([.medium])
        .interactiveDismissDisabled(isWorking)
        .onDisappear { operation?.cancel() }
    }

    @MainActor private func connect(_ link: ConnectLink) async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        if server == nil {
            guard let dashboard = await onboarding.connectDashboard(link, authManager: authManager) else {
                guard !Task.isCancelled else { return }
                errorMessage = onboarding.errorMessage
                return
            }
            guard !Task.isCancelled else { return }
            let store = BotConnectionStore(keychain: authManager.keychain)
            do {
                guard let connection = try store.load(server: dashboard) else { throw HermexPushFailure.noConnection }
                if let webui = link.webui, let url = link.webuiURL {
                    if authManager.servers.contains(where: { $0.id == url.absoluteString }) {
                        await authManager.configure(serverURLString: webui.url, password: webui.password)
                    } else {
                        _ = await authManager.addServer(serverURLString: webui.url, password: webui.password)
                    }
                    guard !Task.isCancelled else { return }
                    guard authManager.lastErrorMessage == nil, authManager.state == .loggedIn(server: url) else {
                        errorMessage = authManager.lastErrorMessage ?? String(localized: "Couldn’t connect to the Web UI.")
                        return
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
                if let server {
                    provisioner = HermexPushProvisioner(server: server, connection: connection)
                }
                authManager.moveOffer = nil
            } catch {
                errorMessage = String(localized: "Could not save sign-in details on this iPhone.")
                return
            }
        }
        if link.push, let provisioner {
            await provisioner.pairOnly()
            guard !Task.isCancelled else { return }
            guard provisioner.completed.contains(.device), !provisioner.notificationsOff,
                  provisioner.failure == nil else {
                errorMessage = provisioner.failure?.message ?? String(localized: "Allow notifications and check the push plugin on your server, then retry.")
                return
            }
        }
        guard !Task.isCancelled else { return }
        dismiss()
    }
}
