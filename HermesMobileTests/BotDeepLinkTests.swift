import XCTest
@testable import HermesMobile

@MainActor final class BotDeepLinkTests: XCTestCase {
    private let serverA = URL(string: "https://a.example")!
    private let serverB = URL(string: "https://b.example")!
    private let connectionID = UUID()

    func testPairLinkRejectsUnsafeHostsCodesAndExtraComponents() throws {
        let code = "0123456789abcdef0123456789abcdef"
        let link = try XCTUnwrap(ConnectLink.parse(URL(string: "https://pocketrelay.dev/pair#host-123." + code)!))
        XCTAssertEqual(link.server.absoluteString, "https://host-123.pocketrelay.dev")
        XCTAssertEqual(link.code, code)
        for text in [
            "https://pocketrelay.dev/pair#ab." + code, "https://pocketrelay.dev/pair#-host." + code,
            "https://pocketrelay.dev/pair#Host." + code, "https://pocketrelay.dev/pair#host.nothex",
            "https://pocketrelay.dev/pair#host.", "https://pocketrelay.dev/pair#host." + code + ".extra",
            "https://other.dev/pair#host." + code, "http://pocketrelay.dev/pair#host." + code,
            "https://pocketrelay.dev:443/pair#host." + code, "https://user@pocketrelay.dev/pair#host." + code,
            "https://pocketrelay.dev/pair?extra=1#host." + code, "https://pocketrelay.dev/pair/extra#host." + code,
            "https://pocketrelay.dev/pair#host.%61" + code.dropFirst(), "pocketrelay://connect#credentials",
            "https://pocketrelay.dev/pair#host." + code.dropLast(), "https://pocketrelay.dev/pair#host." + code + "0",
            "https://pocketrelay.dev/pair#host." + code.uppercased()
        ] + ["relay", "www", "api", "push", "dashboard"].map({ "https://pocketrelay.dev/pair#" + $0 + "." + code }) {
            XCTAssertNil(ConnectLink.parse(try XCTUnwrap(URL(string: text))), text)
        }
    }

    func testRelayProbeRegistersWebuiSignedOutAndKeepsSameKindRepair() async throws {
        try await checkRelayPairing(status: 200, body: "{\"auth_enabled\":true,\"logged_in\":false}", expected: .webui)
    }

    func testRelayProbeKeepsHermesForUnauthorizedOrUnrecognizedStatus() async throws {
        for (status, body) in [(401, "{}"), (200, "{\"version\":\"1\"}"), (200, "not json")] {
            try await checkRelayPairing(status: status, body: body, expected: .hermes)
        }
    }

    func testRelayProbeFailureDoesNotRegisterServer() async throws {
        let (manager, session) = relayHarness()
        defer { session.invalidateAndCancel(); MockURLProtocol.requestHandler = nil }
        let link = ConnectLink(hostID: "fixture-host", code: "fixture-code")
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/_relay/pair" { return self.pairingReply(request) }
            throw URLError(.notConnectedToInternet)
        }
        do {
            let pairing = try await link.redeem(label: "Test", session: session)
            try await manager.addRelayServer(link.server, pairing: pairing, kind: pairing.kind)
            XCTFail("An unreachable probe must fail pairing")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
        XCTAssertTrue(manager.servers.isEmpty)
        XCTAssertEqual(manager.state, .unconfigured)
    }

    func testRelayRepairReplacesHermesAccountWithWebuiAndRemovesOldCredentials() async throws {
        try await checkRelayPairing(status: 200, body: "{\"auth_enabled\":true,\"logged_in\":false}",
                                   expected: .webui, replacingHermes: true)
    }

    private func relayHarness() -> (AuthManager, URLSession) {
        let keychain = InMemoryKeychainStore()
        let registry = ServerRegistry.inMemory(keychain: keychain)
        let manager = AuthManager(keychain: keychain, headerStore: CustomHeaderStore(), serverRegistry: registry,
                                  appLock: AppLock(defaults: .ephemeral(), authenticator: RelayTestAppLockAuthenticator()),
                                  forgetPush: { _ in })
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return (manager, URLSession(configuration: configuration))
    }

    private func pairingReply(_ request: URLRequest) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
         Data("{\"device_key\":\"\(String(repeating: "a", count: 64))\",\"host_name\":\"Fixture\"}".utf8))
    }

    private func checkRelayPairing(status: Int, body: String, expected: ServerKind,
                                   replacingHermes: Bool = false) async throws {
        let (manager, session) = relayHarness()
        defer { session.invalidateAndCancel(); MockURLProtocol.requestHandler = nil }
        let link = ConnectLink(hostID: "fixture-host", code: "fixture-code")
        if replacingHermes {
            try await manager.addRelayServer(link.server, pairing: RelayPairing(deviceKey: "old", hostName: "Old"), kind: .hermes)
            try BotConnectionStore(keychain: manager.keychain).save(
                BotConnection(id: UUID(), name: "Old", address: link.server, username: "old", password: "old"), server: link.server)
        }
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/_relay/pair" { return self.pairingReply(request) }
            XCTAssertEqual(request.url?.path, "/api/auth/status")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Relay-Device"), String(repeating: "a", count: 64))
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let pairing = try await link.redeem(label: "Test", session: session)
        try await manager.addRelayServer(link.server, pairing: pairing, kind: pairing.kind)
        try await manager.addRelayServer(link.server, pairing: pairing, kind: pairing.kind)
        XCTAssertEqual(manager.servers.map(\.kind), [expected])
        XCTAssertEqual(manager.state, .loggedOut(server: link.server))
        XCTAssertEqual(try manager.keychain.load(.relayDeviceKey, scope: link.server.absoluteString), String(repeating: "a", count: 64))
        if replacingHermes { XCTAssertNil(try BotConnectionStore(keychain: manager.keychain).load(server: link.server)) }
    }

    private func destination(
        server: URL? = nil,
        connectionID: UUID? = nil,
        profile: String = "inbox-triage",
        conversation: String? = nil
    ) -> BotDestination {
        BotDestination(server: server ?? serverA, connectionID: connectionID ?? self.connectionID,
                       profile: profile, conversation: conversation)
    }

    private func account(_ server: URL, kind: ServerKind = .webui) -> ServerAccount {
        ServerAccount(id: server.absoluteString, urlString: server.absoluteString, displayName: "",
                      initials: "", headerLogoColorHex: HeaderLogoColor.defaultHex,
                      createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0), kind: kind)
    }

    private func resolve(
        _ destination: BotDestination,
        state: AuthManager.State,
        servers: [URL] = [],
        hermesServers: [URL] = [],
        isBotModeEnabled: Bool = true,
        connectionID: UUID?
    ) -> BotDeepLinkOutcome {
        BotDeepLinkRouter.resolve(destination, state: state,
                                  servers: servers.map { account($0) } + hermesServers.map { account($0, kind: .hermes) },
                                  isBotModeEnabled: isBotModeEnabled, botConnectionID: { _ in connectionID })
    }

    func testAScreenLinkSurvivesTheRoundTrip() throws {
        let id = UUID()
        let server = URL(string: "https://hermes.example")!
        let plain = BotDestination(server: server, connectionID: id, profile: "work")
        XCTAssertEqual(try HermesDeepLink.botDestination(from: XCTUnwrap(HermesDeepLink.botURL(for: plain)))?.opensScreen, false)
        var screen = plain
        screen.opensScreen = true
        XCTAssertEqual(try HermesDeepLink.botDestination(from: XCTUnwrap(HermesDeepLink.botURL(for: screen)))?.opensScreen, true)
    }

    func testAHermesServersLinkOpensItEvenWithBotModeOff() throws {
        let hermes = try XCTUnwrap(URL(string: "http://127.0.0.1:9199"))
        let link = destination(server: hermes)
        let parsed = try XCTUnwrap(HermesDeepLink.botURL(for: link).flatMap(HermesDeepLink.botDestination(from:)))
        XCTAssertEqual(parsed.server.absoluteString, "http://127.0.0.1:9199", "The link names the Hermes server by its id")

        XCTAssertEqual(resolve(parsed, state: .loggedIn(server: serverA), servers: [serverA], hermesServers: [hermes],
                               isBotModeEnabled: false, connectionID: connectionID),
                       .switchServer(account(hermes, kind: .hermes), parsed))
        XCTAssertEqual(resolve(parsed, state: .loggedIn(server: hermes), servers: [serverA], hermesServers: [hermes],
                               isBotModeEnabled: false, connectionID: connectionID), .open(parsed))
        XCTAssertEqual(resolve(destination(), state: .loggedIn(server: hermes), servers: [serverA], hermesServers: [hermes],
                               isBotModeEnabled: false, connectionID: connectionID), .ignore)
    }

    func testLinkRoundTripsTheIdentityItRoutesBy() throws {
        for profile in ["inbox-triage", "Chef de Cuisine", "日報"] {
            let sent = destination(profile: profile, conversation: "root-7")
            let url = try XCTUnwrap(HermesDeepLink.botURL(for: sent))
            XCTAssertEqual(url.scheme, HermesDeepLink.scheme)
            XCTAssertEqual(url.host, HermesDeepLink.botHost)
            XCTAssertEqual(HermesDeepLink.botDestination(from: url), sent)
        }

        let url = try XCTUnwrap(HermesDeepLink.botURL(for: destination()))
        XCTAssertEqual(HermesDeepLink.botDestination(from: url), destination())
    }

    func testLinkIsDroppedWhenItCannotNameOneBotWithoutGuessing() throws {
        let complete = "\(HermesDeepLink.scheme)://bot?server=https://a.example&connection=\(connectionID.uuidString)&profile=inbox-triage"
        XCTAssertNotNil(HermesDeepLink.botDestination(from: try XCTUnwrap(URL(string: complete))))

        for raw in [
            "\(HermesDeepLink.scheme)://bot?connection=\(connectionID.uuidString)&profile=inbox-triage",
            "\(HermesDeepLink.scheme)://bot?server=https://a.example&profile=inbox-triage",
            "\(HermesDeepLink.scheme)://bot?server=https://a.example&connection=not-a-uuid&profile=inbox-triage",
            "\(HermesDeepLink.scheme)://bot?server=https://a.example&connection=\(connectionID.uuidString)&profile=%20",
            "\(HermesDeepLink.scheme)://bot?server=%20&connection=\(connectionID.uuidString)&profile=inbox-triage"
        ] {
            XCTAssertNil(HermesDeepLink.botDestination(from: try XCTUnwrap(URL(string: raw))), raw)
        }

        let trailing = try XCTUnwrap(URL(string: "\(HermesDeepLink.scheme)://bot?server=https://a.example/&connection=\(connectionID.uuidString)&profile=inbox-triage"))
        XCTAssertEqual(HermesDeepLink.botDestination(from: trailing), destination())
    }

    func testBotAndSessionLinksNeverAliasEachOther() throws {
        let bot = try XCTUnwrap(HermesDeepLink.botURL(for: destination()))
        XCTAssertNil(HermesDeepLink.sessionID(from: bot))
        XCTAssertFalse(HermesDeepLink.isNewChatURL(bot))
        XCTAssertFalse(HermesDeepLink.isNewChatInProfileURL(bot))

        let session = try XCTUnwrap(HermesDeepLink.sessionURL(sessionID: "abc"))
        XCTAssertNil(HermesDeepLink.botDestination(from: session))
    }

    func testRemovedServerOrReplacedConnectionOpensTheAppNormally() {
        XCTAssertEqual(resolve(destination(), state: .loggedIn(server: serverB), servers: [serverB],
                               connectionID: connectionID), .ignore)
        XCTAssertEqual(resolve(destination(), state: .loggedIn(server: serverA), servers: [serverA],
                               connectionID: nil), .ignore)
        XCTAssertEqual(resolve(destination(), state: .loggedIn(server: serverA), servers: [serverA],
                               connectionID: UUID()), .ignore)
    }

    func testLinkForTheActiveServerOpens() {
        XCTAssertEqual(resolve(destination(), state: .loggedIn(server: serverA), servers: [serverA, serverB],
                               connectionID: connectionID), .open(destination()))
    }

    func testLinkForAnotherServerSwitchesToItFirst() {
        let outcome = resolve(destination(server: serverB), state: .loggedIn(server: serverA),
                              servers: [serverA, serverB], connectionID: connectionID)
        XCTAssertEqual(outcome, .switchServer(account(serverB), destination(server: serverB)))
    }

    func testSignedOutLinkWaitsForSignIn() {
        XCTAssertEqual(resolve(destination(), state: .loggedOut(server: serverA), servers: [serverA],
                               connectionID: connectionID), .waitForSignIn(destination()))
        XCTAssertEqual(resolve(destination(), state: .unconfigured, servers: [serverA],
                               connectionID: connectionID), .waitForSignIn(destination()))
    }

    func testRosterResolutionMatchesOnlyTheNamedConnectionAndProfile() {
        let connection = BotConnection(id: connectionID, name: "Mac", address: URL(string: "http://hermes.local:9120")!,
                                       username: "user", password: "fixture", hermesVersion: nil)
        let other = BotConnection(id: UUID(), name: "Mac", address: connection.address,
                                  username: "user", password: "fixture", hermesVersion: nil)
        let profiles = [BotProfile(.object(["name": .string("inbox-triage")]))!,
                        BotProfile(.object(["name": .string("default")]))!]

        XCTAssertEqual(BotDeepLinkRouter.profile(for: destination(), connection: connection, profiles: profiles)?.id,
                       "inbox-triage")
        XCTAssertNil(BotDeepLinkRouter.profile(for: destination(), connection: other, profiles: profiles))
        XCTAssertNil(BotDeepLinkRouter.profile(for: destination(), connection: nil, profiles: profiles))
        XCTAssertNil(BotDeepLinkRouter.profile(for: destination(profile: "retired"),
                                               connection: connection, profiles: profiles))
    }

    func testUnknownProfileDismissesThePresentedChatAndLinkedRoot() {
        let profile = BotProfile(.object(["name": .string("inbox-triage")]))!
        let connection = BotConnection(id: connectionID, name: "Fixture", address: serverA,
                                       username: "fixture", password: "fixture")
        let room = BotRoomKey(server: serverA, connectionID: connectionID, roomID: "room")
        for initial in [BotInboxSelection(profile: profile, conversation: "old-root"),
                        BotInboxSelection(room: room)] {
            var selection = initial
            selection.open(destination(profile: "retired", conversation: "stale-root"),
                           connection: connection, profiles: [profile])
            XCTAssertNil(selection.profile)
            XCTAssertNil(selection.room)
            XCTAssertNil(selection.conversation)
        }
    }

    func testValidProfileLinkReplacesRoomAndPreservesExpectedConversation() {
        let profile = BotProfile(.object(["name": .string("inbox-triage")]))!
        let connection = BotConnection(id: connectionID, name: "Fixture", address: serverA,
                                       username: "fixture", password: "fixture")
        var selection = BotInboxSelection(
            room: BotRoomKey(server: serverA, connectionID: connectionID, roomID: "room"))
        selection.open(destination(conversation: "expected-root"), connection: connection, profiles: [profile])
        XCTAssertEqual(selection.profile, profile)
        XCTAssertNil(selection.room)
        XCTAssertEqual(selection.conversation, "expected-root")
    }

    func testEveryBotRouteOpensItsCanonicalChatInTheRegularChat() throws {
        let profile = BotProfile(.object(["name": .string("inbox-triage")]))!
        let connection = BotConnection(id: connectionID, name: "Fixture", address: serverA,
                                       username: "fixture", password: "fixture")
        let row = try XCTUnwrap(BotInboxSelection(profile: profile).chat(server: serverA, connection: connection))
        XCTAssertEqual(row.target, .canonicalChat(profile: "inbox-triage"))
        XCTAssertEqual(row.server, serverA)
        XCTAssertEqual(row.connection.id, connectionID)
        XCTAssertNil(row.linkedRoot)
        XCTAssertNil(row.botChatRoot)

        for (link, root) in [(destination(conversation: "root-1"), "root-1"), (destination(), nil)] {
            var selection = BotInboxSelection()
            let parsed = try XCTUnwrap(HermesDeepLink.botURL(for: link).flatMap(HermesDeepLink.botDestination(from:)))
            selection.open(parsed, connection: connection, profiles: [profile])
            let chat = try XCTUnwrap(selection.chat(server: serverA, connection: connection))
            XCTAssertEqual(chat.target, .canonicalChat(profile: "inbox-triage"))
            XCTAssertEqual(chat.linkedRoot, root)
        }
        XCTAssertNil(BotInboxSelection().chat(server: serverA, connection: connection))

        let elsewhere = BotConnection(id: UUID(), name: "Fixture", address: serverB, username: "fixture", password: "fixture")
        let other = try XCTUnwrap(BotInboxSelection(profile: profile).chat(server: serverB, connection: elsewhere))
        XCTAssertEqual(row.target.draftKey(server: row.server, connectionID: row.connection.id),
                       .bot(server: serverA, connectionID: connectionID, profile: "inbox-triage"))
        XCTAssertEqual(other.target.draftKey(server: other.server, connectionID: other.connection.id),
                       .bot(server: serverB, connectionID: elsewhere.id, profile: "inbox-triage"))
    }

    func testAHeldLinkSurvivesAConnectingOrRetryingInboxButNotAMissingConnection() {
        XCTAssertTrue(BotDeepLinkRouter.inboxCanAnswer(link: .live, hasConnection: true, hasSettled: true))
        XCTAssertFalse(BotDeepLinkRouter.inboxCanAnswer(link: .connecting, hasConnection: true, hasSettled: true))
        XCTAssertFalse(BotDeepLinkRouter.inboxCanAnswer(link: .disconnected, hasConnection: true, hasSettled: true))
        XCTAssertTrue(BotDeepLinkRouter.inboxCanAnswer(link: .idle, hasConnection: false, hasSettled: true))
        XCTAssertFalse(BotDeepLinkRouter.inboxCanAnswer(link: .idle, hasConnection: false, hasSettled: false))
    }

    func testADeepLinkedConversationOpensTheBotsCurrentChat() async {
        for linked in ["root-then", "root-now"] {
            let wire = BotFixtureWire()
            wire.root = "root-now"
            let model = conversation(named: linked, wire: wire)
            await model.activate()
            XCTAssertEqual(model.connectionState, .connected, linked)
            XCTAssertEqual(model.root, "root-now", linked)
            model.suspend()
        }
    }

    private func conversation(named conversation: String, wire: BotFixtureWire) -> HermesConversation {
        HermesConversation(
            server: serverA,
            connection: BotConnection(id: connectionID, name: "Mac", address: URL(string: "http://hermes.local:9120")!,
                                      username: "user", password: "fixture", hermesVersion: nil),
            target: .canonicalChat(profile: "inbox-triage"), linkedRoot: conversation, wire: wire
        )
    }
}

@MainActor private struct RelayTestAppLockAuthenticator: AppLockAuthenticator {
    func capability() -> AppLockCapability {
        AppLockCapability(method: .passcode, hasPasscode: false)
    }

    func authenticate(reason: String) async -> Bool { false }
}
