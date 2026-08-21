import Foundation

struct NotificationLedger {
    private(set) var state: NotificationState

    init(state: NotificationState = .empty) {
        self.state = state
    }

    mutating func ingest(
        _ threads: [GitHubNotificationThread],
        recentLimit: Int
    ) -> [GitHubNotificationThread] {
        let shouldReportChanges = state.hasCompletedInitialSync
        var changedThreads: [GitHubNotificationThread] = []

        for thread in threads {
            let lastSeenUpdate = state.seenThreadUpdates[thread.id]
            let isNewerVersion = lastSeenUpdate.map { thread.updatedAt > $0 } ?? true

            if shouldReportChanges, isNewerVersion {
                changedThreads.append(thread)
            }

            if isNewerVersion {
                state.seenThreadUpdates[thread.id] = thread.updatedAt
            }
        }

        state.hasCompletedInitialSync = true
        mergeRecentThreads(threads, limit: max(1, recentLimit))

        return changedThreads.sorted { $0.updatedAt < $1.updatedAt }
    }

    mutating func updateLastModified(_ value: String?) {
        state.lastModified = value
    }

    mutating func updateUnreadCount(_ value: Int) {
        state.unreadCount = max(0, value)
    }

    private mutating func mergeRecentThreads(
        _ threads: [GitHubNotificationThread],
        limit: Int
    ) {
        var merged = Dictionary(
            state.recentThreads.map { ($0.id, $0) },
            uniquingKeysWith: { current, candidate in
                candidate.updatedAt > current.updatedAt ? candidate : current
            }
        )

        for thread in threads {
            guard let existing = merged[thread.id] else {
                merged[thread.id] = thread
                continue
            }

            if thread.updatedAt > existing.updatedAt {
                merged[thread.id] = thread
            } else if thread.updatedAt == existing.updatedAt {
                var enrichedThread = thread
                enrichedThread.webURL = thread.webURL ?? existing.webURL
                merged[thread.id] = enrichedThread
            }
        }

        state.recentThreads = Array(
            merged.values
                .sorted { $0.updatedAt > $1.updatedAt }
                .prefix(limit)
        )
    }
}
