import Foundation
import KeychainAccess

protocol KeychainStoring {
    func save(_ value: String, forKey key: KeychainStore.Key) throws
    func load(_ key: KeychainStore.Key) throws -> String?
    func delete(_ key: KeychainStore.Key) throws

    func save(_ value: String, forKey key: KeychainStore.Key, scope: String) throws
    func load(_ key: KeychainStore.Key, scope: String) throws -> String?
    func delete(_ key: KeychainStore.Key, scope: String) throws
}

struct KeychainStore: KeychainStoring {
    enum Key: String {
        case serverURL = "server_url"
        case customHeaders = "custom_headers"
        case servers = "servers"
        case botConnection = "bot_connection"
        case pushPairing = "push_pairing"
        case relayDeviceKey = "relay_device_key"
        case screenHolds = "screen_holds"
    }

    private let keychain: Keychain

    init(service: String? = nil) {
        let service = service
            ?? Bundle.main.object(forInfoDictionaryKey: "HermesKeychainService") as? String
            ?? Bundle.main.bundleIdentifier
            ?? "com.yashiel.pocketrelay"
        self.keychain = Keychain(service: service)
            .accessibility(.afterFirstUnlockThisDeviceOnly)
    }

    func save(_ value: String, forKey key: Key) throws {
        try keychain.set(value, key: key.rawValue)
    }

    func load(_ key: Key) throws -> String? {
        try keychain.get(key.rawValue)
    }

    func delete(_ key: Key) throws {
        try keychain.remove(key.rawValue)
    }

    func save(_ value: String, forKey key: Key, scope: String) throws {
        try keychain.set(value, key: Self.scopedKey(key, scope: scope))
    }

    func load(_ key: Key, scope: String) throws -> String? {
        try keychain.get(Self.scopedKey(key, scope: scope))
    }

    func delete(_ key: Key, scope: String) throws {
        try keychain.remove(Self.scopedKey(key, scope: scope))
    }

    static func scopedKey(_ key: Key, scope: String) -> String {
        "\(key.rawValue)::\(scope)"
    }
}

final class RelayDeviceKeyProvider: @unchecked Sendable {
    static let shared = RelayDeviceKeyProvider()
    static let headerName = "X-Relay-Device"
    private let keychain: any KeychainStoring
    private let registry: ServerRegistry

    init(keychain: any KeychainStoring = KeychainStore(), registry: ServerRegistry = .shared) {
        self.keychain = keychain
        self.registry = registry
    }

    static func isRelayServer(_ server: URL) -> Bool {
        server.host?.hasSuffix(".pocketrelay.dev") == true
    }

    func key(for url: URL) -> String? {
        guard url.scheme == "https", Self.isRelayServer(url),
              let server = registry.servers.compactMap({ URL(string: $0.urlString) }).first(where: {
                  $0.scheme == "https" && APIClient.isSameOrigin(url, as: $0)
              }) else { return nil }
        return try? keychain.load(.relayDeviceKey, scope: server.absoluteString)
    }

    func apply(to request: inout URLRequest) {
        guard let url = request.url else { return }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if parts?.scheme == "wss" { parts?.scheme = "https" }
        let value = parts?.url.flatMap { key(for: $0) }
        request.setValue(value, forHTTPHeaderField: Self.headerName)
    }
}
