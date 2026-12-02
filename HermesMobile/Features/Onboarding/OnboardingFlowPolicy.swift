import Foundation

enum OnboardingFlowPolicy {
    static let setupPageCount = 1
    static let agentPromptPageIndex = 0


    static func page(after page: Int) -> Int? {
        page + 1 < setupPageCount ? page + 1 : nil
    }

    static func clipboardLink(_ text: String?) -> ConnectLink? {
        guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return ConnectLink.parse(url)
    }
}
