import Foundation

enum AppConfig {
    static let repositoryURL = URL(staticString: "https://github.com/yashiels/pocket-relay")
    static let reportProblemURL = URL(staticString: "https://github.com/yashiels/pocket-relay/issues/new/choose")
    static let bugReportURL = URL(staticString: "https://github.com/yashiels/pocket-relay/issues/new?template=bug_report.yml")
    static let triagePlaybookURL = URL(staticString: "https://raw.githubusercontent.com/yashiels/pocket-relay/master/.github/triage/PLAYBOOK.md")
}

extension URL {
    init(staticString string: StaticString) {
        let value = string.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }
        guard let url = URL(string: value) else {
            preconditionFailure("Invalid static URL literal: \(value)")
        }
        self = url
    }
}
