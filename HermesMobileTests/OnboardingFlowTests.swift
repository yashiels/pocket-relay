import XCTest
@testable import HermesMobile

final class OnboardingFlowTests: XCTestCase {
    @MainActor func testNotificationSignInFieldsClearOnlyAfterTheConnectionIsSaved() async throws {
        defer { HermesHostFixture.reset() }
        let server = URL(string: "https://webui.example")!
        for failsSave in [true, false] {
            let keychain = FailingKeychain()
            let manager = AuthManager(keychain: keychain,
                                      clientFactory: { _ in MockAuthAPIClient(authStatus: AuthStatusResponse(authEnabled: false)) },
                                      headerStore: CustomHeaderStore(), serverRegistry: ServerRegistry.inMemory(),
                                      hermesConnections: HermesConnections(), preferences: .ephemeral())
            await manager.configure(serverURLString: server.absoluteString, password: "")
            if failsSave { keychain.failingKeys = [.botConnection] }
            let form = OnboardingViewModel(entry: .addServer,
                                           hermesConfiguration: { HermesHostFixture.configuration { _ in nil } },
                                           hermesGateway: .init(socketFactory: { _ in BotScriptedSocket() }),
                                           makeProvisioner: { server, _ in HermexPushProvisioner(server: server, connection: nil) })
            form.notificationDashboardURL = "https://hermes.example"
            form.notificationUsername = "owner"
            form.notificationPassword = "secret"

            await form.connectNotificationDashboard(server: server, authManager: manager)

            let stored = try BotConnectionStore(keychain: keychain).load(server: server)
            XCTAssertEqual(form.notificationDashboardURL, failsSave ? "https://hermes.example" : "")
            XCTAssertEqual(form.notificationUsername, failsSave ? "owner" : "")
            XCTAssertEqual(form.notificationPassword, failsSave ? "secret" : "")
            XCTAssertEqual(form.notificationConnectionError != nil, failsSave)
            if failsSave {
                XCTAssertNil(stored)
                XCTAssertNil(form.notificationsProvisioner)
            } else {
                XCTAssertEqual(stored?.username, "owner")
                XCTAssertEqual(stored?.password, "secret")
                XCTAssertNotNil(form.notificationsProvisioner)
            }
            XCTAssertEqual(manager.servers.count, 1)
        }
    }

    @MainActor func testUnavailableStoredDashboardSignInSurfacesNotificationFailureAndKeepsTheServer() async throws {
        let server = URL(string: "https://hermes.example")!
        for corruptsRecord in [false, true] {
            let keychain = InMemoryKeychainStore()
            let manager = AuthManager(keychain: keychain, headerStore: CustomHeaderStore(),
                                      serverRegistry: ServerRegistry.inMemory(keychain: keychain),
                                      hermesConnections: HermesConnections(), preferences: .ephemeral())
            let record = BotConnection(id: UUID(), name: "Host", address: server, username: "owner", password: "secret")
            XCTAssertTrue(manager.addHermesServer(record))
            if corruptsRecord {
                try keychain.save("invalid", forKey: .botConnection, scope: server.absoluteString)
            } else {
                try keychain.delete(.botConnection, scope: server.absoluteString)
            }
            let form = OnboardingViewModel(entry: .addServer)

            await form.pairNotifications(server: server, authManager: manager)

            XCTAssertNotNil(form.notificationConnectionError)
            XCTAssertNil(form.notificationsProvisioner)
            XCTAssertEqual(manager.servers.count, 1)
            XCTAssertEqual(manager.state, .loggedIn(server: server))
        }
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
