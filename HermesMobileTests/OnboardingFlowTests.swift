import XCTest
@testable import HermesMobile

final class OnboardingFlowTests: XCTestCase {
    @MainActor func testConnectLinkUpdatesTheExistingDashboardCredentialsWithoutDuplicatingIt() async throws {
        defer { HermesHostFixture.reset() }
        let keychain = InMemoryKeychainStore()
        let manager = AuthManager(keychain: keychain, headerStore: CustomHeaderStore(),
                                  serverRegistry: ServerRegistry.inMemory(keychain: keychain),
                                  hermesConnections: HermesConnections(), preferences: .ephemeral())
        let address = URL(string: "https://hermes.example")!
        let original = BotConnection(id: UUID(), name: "Old", address: address, username: "old", password: "old")
        XCTAssertTrue(manager.addHermesServer(original))
        let link = ConnectLink(v: 1, name: "Jarvis", dashboard: .init(url: address.absoluteString, username: "", password: "new"),
                               webui: nil, push: true)
        let form = OnboardingViewModel(entry: .addServer, hermesConfiguration: { HermesHostFixture.configuration { _ in nil } },
                                       hermesGateway: .init(socketFactory: { _ in BotScriptedSocket() }))

        let connected = await form.connectDashboard(link, authManager: manager)

        XCTAssertEqual(connected, address, form.errorMessage ?? "")
        XCTAssertEqual(manager.servers.count, 1)
        XCTAssertEqual(manager.servers.first?.displayName, "Jarvis")
        let saved = try XCTUnwrap(BotConnectionStore(keychain: keychain).load(server: address))
        XCTAssertEqual(saved.id, original.id)
        XCTAssertEqual(saved.name, "Jarvis")
        XCTAssertEqual(saved.username, "")
        XCTAssertEqual(saved.password, "new")
        XCTAssertEqual(manager.state, .loggedIn(server: address))
    }


    func testSetupEndsOnTheAddServerSheet() {
        let next = OnboardingFlowPolicy.page(after: OnboardingFlowPolicy.agentPromptPageIndex)
        XCTAssertEqual(next, 1)
        XCTAssertNil(OnboardingFlowPolicy.page(after: 1))
    }

    func testPastingAConnectLinkParsesItsFragmentAndRejectsGarbage() throws {
        let payload = Data(#"{"v":1,"name":"Host","dashboard":{"url":"https://host.example","username":"owner","password":"secret"},"push":true}"#.utf8)
        let encoded = payload.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let link = try XCTUnwrap(OnboardingFlowPolicy.clipboardLink("  pocketrelay://connect#" + encoded + "\n"))
        XCTAssertEqual(link.dashboard.password, "secret")
        XCTAssertNil(OnboardingFlowPolicy.clipboardLink("garbage"))
        XCTAssertNil(OnboardingFlowPolicy.clipboardLink(nil))
        XCTAssertNil(OnboardingFlowPolicy.clipboardLink("pocketrelay://connect#garbage"))
    }

    @MainActor func testWebUIWithoutNotificationCredentialsSavesWithoutPairing() async throws {
        defer { HermesHostFixture.reset() }
        let keychain = InMemoryKeychainStore()
        let manager = AuthManager(keychain: keychain,
                                  clientFactory: { _ in MockAuthAPIClient(authStatus: AuthStatusResponse(authEnabled: false, loggedIn: false)) },
                                  probeClientFactory: { _, _ in MockAuthAPIClient(authStatus: AuthStatusResponse(authEnabled: false, loggedIn: false)) },
                                  headerStore: CustomHeaderStore(), serverRegistry: ServerRegistry.inMemory(keychain: keychain),
                                  hermesConnections: HermesConnections(), preferences: .ephemeral())
        var paired = false
        let form = OnboardingViewModel(entry: .addServer,
                                       hermesConfiguration: { HermesHostFixture.configuration { _ in .json(404, .object([:])) } },
                                       makeProvisioner: { server, connection in
                                           paired = true
                                           return HermexPushProvisioner(server: server, connection: connection)
                                       })
        form.serverURLString = "http://localhost:8787"
        form.notificationDashboardURL = form.suggestedDashboardURL
        let server = await form.connectWithNotifications(authManager: manager)
        XCTAssertNotNil(server, form.errorMessage ?? "")
        XCTAssertFalse(paired)
        XCTAssertNil(form.notificationConnectionError)
        XCTAssertEqual(manager.servers.count, 1)
    }
}
