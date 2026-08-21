import Foundation

enum GitHubNotificationsFetchResult: Equatable, Sendable {
    case notModified(pollInterval: TimeInterval)
    case updated(
        threads: [GitHubNotificationThread],
        lastModified: String?,
        pollInterval: TimeInterval
    )
}
