import Foundation

struct ConnectLink: Decodable {
    struct Dashboard: Decodable {
        let url: String
        let username: String
        let password: String
    }

    struct WebUI: Decodable {
        let url: String
        let password: String
    }

    let v: Int
    let name: String
    let dashboard: Dashboard
    let webui: WebUI?
    let push: Bool

    var dashboardURL: URL { try! BotConnection.address(dashboard.url) }
    var webuiURL: URL? { webui.flatMap { try? AuthManager.normalizedServerURL(from: $0.url) } }

    static func matches(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "pocketrelay" && url.host?.lowercased() == "connect"
    }

    static func parse(_ url: URL) -> ConnectLink? {
        guard matches(url), let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment,
              !fragment.isEmpty,
              fragment.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        var encoded = fragment.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let data = Data(base64Encoded: encoded),
              let link = try? JSONDecoder().decode(ConnectLink.self, from: data), link.v == 1,
              validAddress(link.dashboard.url), (try? BotConnection.address(link.dashboard.url)) != nil else { return nil }
        if let webui = link.webui {
            guard validAddress(webui.url), (try? AuthManager.normalizedServerURL(from: webui.url)) != nil else { return nil }
        }
        return link
    }

    private static func validAddress(_ raw: String) -> Bool {
        guard let parts = URLComponents(string: raw), ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return false }
        return true
    }
}
