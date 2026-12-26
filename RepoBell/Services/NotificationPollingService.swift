import Foundation

struct NotificationPollingResult: Equatable, Sendable {
    let changedThreads: [GitHubNotificationThread]
    let recentThreads: [GitHubNotificationThread]
    let unreadCount: Int
    let nextPollInterval: TimeInterval
}

protocol NotificationPolling: Sendable {
    func poll() async throws -> NotificationPollingResult
}

actor NotificationPollingService: NotificationPolling {
    static let defaultRecentLimit = RepoBellPreferences.maximumRecentNotificationLimit

    private let notificationsService: any GitHubNotificationsFetching
    private let webURLResolver: any GitHubWebURLResolving
    private let stateStore: NotificationStateStore
    private let recentLimit: Int
    private var ledger: NotificationLedger?

    init(
        notificationsService: any GitHubNotificationsFetching = GitHubNotificationsService(),
        webURLResolver: any GitHubWebURLResolving = GitHubWebURLResolver(),
        stateStore: NotificationStateStore = NotificationStateStore(),
        recentLimit: Int = defaultRecentLimit
    ) {
        self.notificationsService = notificationsService
        self.webURLResolver = webURLResolver
        self.stateStore = stateStore
        self.recentLimit = max(1, recentLimit)
    }

    func poll() async throws -> NotificationPollingResult {
        let currentLedger = try await loadedLedger()
        let fetchResult = try await notificationsService.fetchNotifications(
            ifModifiedSince: currentLedger.state.lastModified
        )

        switch fetchResult {
        case let .notModified(pollInterval):
            return NotificationPollingResult(
                changedThreads: [],
                recentThreads: currentLedger.state.recentThreads,
                unreadCount: currentLedger.state.unreadCount,
                nextPollInterval: pollInterval
            )

        case let .updated(threads, lastModified, pollInterval):
            var candidateLedger = currentLedger
            let changedThreads = candidateLedger.ingest(threads, recentLimit: recentLimit)
            let resolvedThreads = try await resolveWebURLs(
                for: Self.uniqueThreads(changedThreads + candidateLedger.state.recentThreads)
            )

            _ = candidateLedger.ingest(resolvedThreads, recentLimit: recentLimit)
            candidateLedger.updateLastModified(lastModified)
            candidateLedger.updateUnreadCount(threads.lazy.filter(\.unread).count)

            try Task.checkCancellation()
            try await stateStore.save(candidateLedger.state)
            ledger = candidateLedger

            let resolvedByID = Dictionary(
                resolvedThreads.map { ($0.id, $0) },
                uniquingKeysWith: { current, candidate in
                    candidate.updatedAt >= current.updatedAt ? candidate : current
                }
            )
            let enrichedChanges = changedThreads.map { resolvedByID[$0.id] ?? $0 }

            return NotificationPollingResult(
                changedThreads: enrichedChanges,
                recentThreads: candidateLedger.state.recentThreads,
                unreadCount: candidateLedger.state.unreadCount,
                nextPollInterval: pollInterval
            )
        }
    }

    private func loadedLedger() async throws -> NotificationLedger {
        if let ledger {
            return ledger
        }

        let state = try await stateStore.load()
        let loadedLedger = NotificationLedger(state: state)
        ledger = loadedLedger
        return loadedLedger
    }

    private func resolveWebURLs(
        for threads: [GitHubNotificationThread]
    ) async throws -> [GitHubNotificationThread] {
        var resolvedThreads: [GitHubNotificationThread] = []
        resolvedThreads.reserveCapacity(threads.count)

        for var thread in threads {
            do {
                thread.webURL = try await webURLResolver.resolveWebURL(for: thread)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as GitHubWebURLResolutionError {
                switch error {
                case .cliUnavailable:
                    throw GitHubNotificationsError.cliUnavailable
                case .authenticationRequired:
                    throw GitHubNotificationsError.authenticationRequired
                case let .rateLimited(retryAfter):
                    throw GitHubNotificationsError.rateLimited(retryAfter: retryAfter)
                case .transportUnavailable:
                    throw GitHubNotificationsError.transportUnavailable
                case let .serverUnavailable(statusCode):
                    throw GitHubNotificationsError.serverUnavailable(statusCode: statusCode)
                case .permissionDenied, .resourceUnavailable, .requestFailed, .invalidResponse:
                    break
                }
            } catch {
                throw GitHubNotificationsError.transportUnavailable
            }
            resolvedThreads.append(thread)
        }

        return resolvedThreads
    }

    private static func uniqueThreads(
        _ threads: [GitHubNotificationThread]
    ) -> [GitHubNotificationThread] {
        var visited = Set<String>()
        return threads.filter { visited.insert($0.id).inserted }
    }
}
