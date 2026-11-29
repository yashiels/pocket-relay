import Foundation

enum OnboardingFlowPolicy {
    static let setupPageCount = 2
    static let agentPromptPageIndex = 0

    static let setupPrompt = """
Connect my iPhone to this running Hermes host with Pocket Relay.
Use your existing tools to read the running dashboard and Web UI HTTPS / ts.net addresses and credentials from your active profile config. Never guess credentials; report if unavailable.
Do not reinstall Hermes or Web UI or change routes. Only repair missing sign-in or HTTPS, and say what you repaired without exposing secrets.
Ensure hermex-push is installed and enabled on the profile the gateway runs, with relay URL https://relay.pocketrelay.dev.
If missing, install it from https://github.com/yashiels/pocket-relay-push.git#plugin using the supported plugin installer.
If installing or enabling hermex-push needs a gateway restart, reply with the connect link first, then announce the restart and restart the gateway.
Build exactly this v1 JSON, replacing placeholders: {"v":1,"name":"HOST NAME","dashboard":{"url":"HTTPS DASHBOARD URL","username":"USERNAME","password":"PASSWORD"},"webui":{"url":"HTTPS WEB UI URL","password":"WEB UI PASSWORD"},"push":true}
Omit webui if none is running. Encode the JSON as UTF-8 base64url without padding.
Reply with pocketrelay://connect#ENCODED_JSON and no secrets beyond that link. Include only a non-secret repair notice if you repaired sign-in or HTTPS.
"""

    static let tailscaleAppStoreURL = URL(string: "itms-apps://apps.apple.com/us/app/tailscale/id1470499037")!
    static let tailscaleAppStoreFallbackURL = URL(string: "https://apps.apple.com/us/app/tailscale/id1470499037")!

    static func page(after page: Int) -> Int? {
        page + 1 < setupPageCount ? page + 1 : nil
    }

    static func clipboardLink(_ text: String?) -> ConnectLink? {
        guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return ConnectLink.parse(url)
    }
}
