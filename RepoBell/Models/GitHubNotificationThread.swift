import Foundation

struct GitHubNotificationThread: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let repositoryFullName: String
    let title: String
    let subjectType: GitHubSubjectType
    let reason: String
    var unread: Bool
    let updatedAt: Date
    let subjectAPIURL: URL?
    let latestCommentAPIURL: URL?
    var webURL: URL?
}

extension GitHubSubjectType {
    var systemImage: String {
        switch self {
        case .issue:
            "exclamationmark.circle"
        case .pullRequest:
            "arrow.triangle.branch"
        case .discussion:
            "bubble.left.and.bubble.right"
        case .commit:
            "number"
        case .release:
            "tag"
        case .repositoryInvitation:
            "person.badge.plus"
        case .checkSuite:
            "checkmark.circle"
        case .unknown:
            "bell"
        }
    }
}

enum GitHubSubjectType: Equatable, Hashable, Sendable {
    case issue
    case pullRequest
    case discussion
    case commit
    case release
    case repositoryInvitation
    case checkSuite
    case unknown(String)

    init(apiValue: String) {
        switch apiValue {
        case "Issue":
            self = .issue
        case "PullRequest":
            self = .pullRequest
        case "Discussion":
            self = .discussion
        case "Commit":
            self = .commit
        case "Release":
            self = .release
        case "RepositoryInvitation":
            self = .repositoryInvitation
        case "CheckSuite":
            self = .checkSuite
        default:
            self = .unknown(apiValue)
        }
    }

    var apiValue: String {
        switch self {
        case .issue:
            "Issue"
        case .pullRequest:
            "PullRequest"
        case .discussion:
            "Discussion"
        case .commit:
            "Commit"
        case .release:
            "Release"
        case .repositoryInvitation:
            "RepositoryInvitation"
        case .checkSuite:
            "CheckSuite"
        case let .unknown(value):
            value
        }
    }
}

extension GitHubSubjectType: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(apiValue: try container.decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(apiValue)
    }
}
