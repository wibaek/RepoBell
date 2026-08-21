import Foundation

struct NotificationState: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let empty = NotificationState()

    var schemaVersion = currentSchemaVersion
    var hasCompletedInitialSync = false
    var lastModified: String?
    var seenThreadUpdates: [String: Date] = [:]
    var recentThreads: [GitHubNotificationThread] = []
}
