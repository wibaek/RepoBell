import Foundation
import XCTest
@testable import RepoBell

final class NotificationPollingServiceTests: XCTestCase {
    func testInitialPollEstablishesBaselineAndPersistsResolvedRecentThreads() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let older = makeThread(id: "1", updatedAt: date(100))
        let newer = makeThread(id: "2", updatedAt: date(200))
        let fetcher = SequenceNotificationsFetcher(responses: [
            .updated(
                threads: [older, newer],
                lastModified: "Fri, 21 Aug 2026 06:00:00 GMT",
                pollInterval: 75
            ),
        ])
        let resolver = StubWebURLResolver()
        let store = NotificationStateStore(fileURL: fileURL)
        let service = NotificationPollingService(
            notificationsService: fetcher,
            webURLResolver: resolver,
            stateStore: store,
            recentLimit: 10
        )

        let result = try await service.poll()
        let savedState = try await store.load()

        XCTAssertTrue(result.changedThreads.isEmpty)
        XCTAssertEqual(result.recentThreads.map(\.id), ["2", "1"])
        XCTAssertEqual(result.unreadCount, 2)
        XCTAssertEqual(result.nextPollInterval, 75)
        XCTAssertTrue(savedState.hasCompletedInitialSync)
        XCTAssertEqual(savedState.lastModified, "Fri, 21 Aug 2026 06:00:00 GMT")
        XCTAssertEqual(savedState.unreadCount, 2)
        XCTAssertEqual(
            savedState.recentThreads.compactMap(\.webURL),
            [webURL(id: "2"), webURL(id: "1")]
        )
    }

    func testLaterPollReportsOnlyNewVersionsAndUsesPersistedValidator() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let baseline = makeThread(id: "1", updatedAt: date(100))
        let updated = makeThread(id: "1", updatedAt: date(300))
        let new = makeThread(id: "2", updatedAt: date(200))
        let fetcher = SequenceNotificationsFetcher(responses: [
            .updated(threads: [baseline], lastModified: "validator-1", pollInterval: 60),
            .updated(threads: [updated, new], lastModified: "validator-2", pollInterval: 90),
        ])
        let resolver = StubWebURLResolver()
        let store = NotificationStateStore(fileURL: fileURL)
        let service = NotificationPollingService(
            notificationsService: fetcher,
            webURLResolver: resolver,
            stateStore: store
        )

        _ = try await service.poll()
        let result = try await service.poll()
        let validators = await fetcher.receivedValidators()

        XCTAssertEqual(result.changedThreads.map(\.id), ["2", "1"])
        XCTAssertEqual(result.changedThreads.compactMap(\.webURL), [webURL(id: "2"), webURL(id: "1")])
        XCTAssertEqual(result.unreadCount, 2)
        XCTAssertEqual(result.nextPollInterval, 90)
        XCTAssertEqual(validators, [nil, "validator-1"])
    }

    func testNotModifiedReusesPersistedSnapshotWithoutResolvingURLs() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        var recent = makeThread(id: "1", updatedAt: date(100))
        recent.webURL = webURL(id: "1")
        let store = NotificationStateStore(fileURL: fileURL)
        try await store.save(NotificationState(
            hasCompletedInitialSync: true,
            lastModified: "validator",
            seenThreadUpdates: [recent.id: recent.updatedAt],
            recentThreads: [recent],
            unreadCount: 7
        ))
        let fetcher = SequenceNotificationsFetcher(responses: [
            .notModified(pollInterval: 120),
        ])
        let resolver = StubWebURLResolver()
        let service = NotificationPollingService(
            notificationsService: fetcher,
            webURLResolver: resolver,
            stateStore: store
        )

        let result = try await service.poll()
        let validators = await fetcher.receivedValidators()
        let resolvedIDs = await resolver.resolvedIDs()

        XCTAssertEqual(result.changedThreads, [])
        XCTAssertEqual(result.recentThreads, [recent])
        XCTAssertEqual(result.unreadCount, 7)
        XCTAssertEqual(result.nextPollInterval, 120)
        XCTAssertEqual(validators, ["validator"])
        XCTAssertEqual(resolvedIDs, [])
    }

    func testOneUnresolvableThreadDoesNotAbortInboxSync() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let unavailable = makeThread(id: "1", updatedAt: date(100))
        let available = makeThread(id: "2", updatedAt: date(200))
        let fetcher = SequenceNotificationsFetcher(responses: [
            .updated(threads: [unavailable, available], lastModified: nil, pollInterval: 60),
        ])
        let resolver = StubWebURLResolver(failingIDs: ["1"])
        let store = NotificationStateStore(fileURL: fileURL)
        let service = NotificationPollingService(
            notificationsService: fetcher,
            webURLResolver: resolver,
            stateStore: store
        )

        let result = try await service.poll()

        XCTAssertEqual(result.recentThreads.first(where: { $0.id == "1" })?.webURL, nil)
        XCTAssertEqual(result.recentThreads.first(where: { $0.id == "2" })?.webURL, webURL(id: "2"))
    }

    func testRateLimitStopsFurtherLookupsAndPreservesValidator() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let store = NotificationStateStore(fileURL: fileURL)
        let baseline = NotificationState(hasCompletedInitialSync: true, lastModified: "previous")
        try await store.save(baseline)
        let fetcher = SequenceNotificationsFetcher(responses: [
            .updated(
                threads: (1...50).map { makeThread(id: String($0), updatedAt: date(TimeInterval($0))) },
                lastModified: "next",
                pollInterval: 60
            ),
        ])
        let resolver = StubWebURLResolver(fixedError: .rateLimited(retryAfter: 120))
        let service = NotificationPollingService(
            notificationsService: fetcher,
            webURLResolver: resolver,
            stateStore: store
        )

        do {
            _ = try await service.poll()
            XCTFail("Expected rate limit")
        } catch let error as GitHubNotificationsError {
            XCTAssertEqual(error, .rateLimited(retryAfter: 120))
        }
        let ids = await resolver.resolvedIDs()
        let state = try await store.load()
        XCTAssertEqual(ids, ["1"])
        XCTAssertEqual(state, baseline)
    }

    func testAuthenticationFailureDuringResolutionAbortsBeforeSavingBaseline() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let fetcher = SequenceNotificationsFetcher(responses: [
            .updated(
                threads: [makeThread(id: "1", updatedAt: date(100))],
                lastModified: "validator",
                pollInterval: 60
            ),
        ])
        let resolver = StubWebURLResolver(fixedError: .authenticationRequired)
        let store = NotificationStateStore(fileURL: fileURL)
        let service = NotificationPollingService(
            notificationsService: fetcher,
            webURLResolver: resolver,
            stateStore: store
        )

        do {
            _ = try await service.poll()
            XCTFail("Expected authentication failure")
        } catch let error as GitHubNotificationsError {
            XCTAssertEqual(error, .authenticationRequired)
        }
        let state = try await store.load()
        XCTAssertEqual(state, .empty)
    }

    private func makeThread(id: String, updatedAt: Date) -> GitHubNotificationThread {
        GitHubNotificationThread(
            id: id,
            repositoryFullName: "wibaek/RepoBell",
            title: "Notification \(id)",
            subjectType: .issue,
            reason: "subscribed",
            unread: true,
            updatedAt: updatedAt,
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/\(id)"),
            latestCommentAPIURL: nil,
            webURL: nil
        )
    }

    private func webURL(id: String) -> URL {
        URL(string: "https://github.com/wibaek/RepoBell/issues/\(id)")!
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    private func makeTemporaryFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "RepoBellPollingTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "state.json", directoryHint: .notDirectory)
    }
}

private actor SequenceNotificationsFetcher: GitHubNotificationsFetching {
    private var responses: [GitHubNotificationsFetchResult]
    private var validators: [String?] = []

    init(responses: [GitHubNotificationsFetchResult]) {
        self.responses = responses
    }

    func fetchNotifications(ifModifiedSince: String?) async throws -> GitHubNotificationsFetchResult {
        validators.append(ifModifiedSince)
        return responses.removeFirst()
    }

    func receivedValidators() -> [String?] {
        validators
    }
}

private actor StubWebURLResolver: GitHubWebURLResolving {
    private let failingIDs: Set<String>
    private let fixedError: GitHubWebURLResolutionError?
    private var ids: [String] = []

    init(
        failingIDs: Set<String> = [],
        fixedError: GitHubWebURLResolutionError? = nil
    ) {
        self.failingIDs = failingIDs
        self.fixedError = fixedError
    }

    func resolveWebURL(for thread: GitHubNotificationThread) async throws -> URL {
        ids.append(thread.id)
        if let fixedError {
            throw fixedError
        }
        if failingIDs.contains(thread.id) {
            throw GitHubWebURLResolutionError.resourceUnavailable
        }
        return URL(string: "https://github.com/wibaek/RepoBell/issues/\(thread.id)")!
    }

    func resolvedIDs() -> [String] {
        ids
    }
}
