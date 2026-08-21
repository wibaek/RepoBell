import Foundation

struct NotificationState: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let empty = NotificationState()

    var schemaVersion: Int
    var hasCompletedInitialSync: Bool
    var lastModified: String?
    var seenThreadUpdates: [String: Date]
    var recentThreads: [GitHubNotificationThread]
    var unreadCount: Int

    init(
        schemaVersion: Int = currentSchemaVersion,
        hasCompletedInitialSync: Bool = false,
        lastModified: String? = nil,
        seenThreadUpdates: [String: Date] = [:],
        recentThreads: [GitHubNotificationThread] = [],
        unreadCount: Int = 0
    ) {
        self.schemaVersion = schemaVersion
        self.hasCompletedInitialSync = hasCompletedInitialSync
        self.lastModified = lastModified
        self.seenThreadUpdates = seenThreadUpdates
        self.recentThreads = recentThreads
        self.unreadCount = unreadCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        hasCompletedInitialSync = try container.decode(Bool.self, forKey: .hasCompletedInitialSync)
        lastModified = try container.decodeIfPresent(String.self, forKey: .lastModified)
        seenThreadUpdates = try container.decode([String: Date].self, forKey: .seenThreadUpdates)
        recentThreads = try container.decode([GitHubNotificationThread].self, forKey: .recentThreads)
        unreadCount = try container.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0
    }
}
