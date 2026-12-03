import Foundation

struct ConnectLink: Equatable {
    let hostID: String
    let code: String

    var server: URL { URL(string: "https://\(hostID).pocketrelay.dev")! }

    static func matches(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "pocketrelay.dev" && url.path == "/pair"
    }

    static func parse(_ url: URL) -> ConnectLink? {
        guard matches(url), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil,
              let fragment = parts.percentEncodedFragment else { return nil }
        let values = fragment.split(separator: ".", omittingEmptySubsequences: false)
        guard values.count == 2,
              values[0].range(of: "^[a-z0-9][a-z0-9-]{2,62}$", options: .regularExpression) != nil,
              !["relay", "www", "api", "push", "dashboard"].contains(String(values[0])),
              values[1].count == 32, values[1].utf8.allSatisfy({
                  (48...57).contains($0) || (97...102).contains($0)
              }) else { return nil }
        return ConnectLink(hostID: String(values[0]), code: String(values[1]))
    }

    func redeem(label: String, session: URLSession = .shared) async throws -> RelayPairing {
        var request = URLRequest(url: server.appendingPathComponent("_relay/pair"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["code": code, "label": label])
        let (data, response) = try await session.data(for: request, delegate: CrossOriginHeaderStripper(baseURL: server, sentHeaders: []))
        guard let response = response as? HTTPURLResponse else { throw APIError.invalidServerURL }
        guard response.statusCode == 200 else {
            throw APIError.http(statusCode: response.statusCode, body: nil)
        }
        var pairing = try JSONDecoder().decode(RelayPairing.self, from: data)
        guard pairing.deviceKey.count == 64, pairing.deviceKey.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { throw APIError.invalidServerURL }
        var probe = URLRequest(url: Endpoint.authStatus.url(relativeTo: server))
        probe.cachePolicy = .reloadIgnoringLocalCacheData
        probe.setValue(pairing.deviceKey, forHTTPHeaderField: RelayDeviceKeyProvider.headerName)
        let (statusData, statusResponse) = try await session.data(
            for: probe, delegate: CrossOriginHeaderStripper(baseURL: server, sentHeaders: []))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        if (statusResponse as? HTTPURLResponse)?.statusCode == 200,
           let status = try? decoder.decode(AuthStatusResponse.self, from: statusData),
           status.authEnabled != nil, status.loggedIn != nil {
            pairing.kind = .webui
        }
        return pairing
    }
}

struct RelayPairing: Decodable {
    let deviceKey: String
    let hostName: String
    var kind: ServerKind = .hermes

    enum CodingKeys: String, CodingKey {
        case deviceKey = "device_key"
        case hostName = "host_name"
    }
}
