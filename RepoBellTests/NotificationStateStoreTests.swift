import Foundation
import XCTest
@testable import RepoBell

final class NotificationStateStoreTests: XCTestCase {
    func testMissingFileLoadsEmptyState() async throws {
        let fileURL = makeTemporaryFileURL()
        let store = NotificationStateStore(fileURL: fileURL)

        let loadedState = try await store.load()

        XCTAssertEqual(loadedState, .empty)
    }

    func testStateRoundTripsThroughJSONFile() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let store = NotificationStateStore(fileURL: fileURL)
        let thread = GitHubNotificationThread(
            id: "42",
            repositoryFullName: "wibaek/RepoBell",
            title: "Persist me",
            subjectType: .pullRequest,
            reason: "review_requested",
            unread: true,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/pulls/42"),
            latestCommentAPIURL: nil,
            webURL: URL(string: "https://github.com/wibaek/RepoBell/pull/42")
        )
        let state = NotificationState(
            hasCompletedInitialSync: true,
            lastModified: "Fri, 21 Aug 2026 06:00:00 GMT",
            seenThreadUpdates: [thread.id: thread.updatedAt],
            recentThreads: [thread]
        )

        try await store.save(state)
        let loadedState = try await store.load()

        XCTAssertEqual(loadedState, state)
    }

    func testSavingPreservesAllSeenUpdatesRegardlessOfKeyOrder() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let store = NotificationStateStore(fileURL: fileURL)
        let updates = Dictionary(uniqueKeysWithValues: (1...2000).map { id in
            (String(id), Date(timeIntervalSince1970: TimeInterval(id)))
        })
        let state = NotificationState(hasCompletedInitialSync: true, seenThreadUpdates: updates)

        try await store.save(state)
        let loaded = try await store.load()

        XCTAssertEqual(loaded, state)
    }

    func testLegacyStateWithoutUnreadCountUsesZero() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = Data("""
        {
          "schemaVersion": 1,
          "hasCompletedInitialSync": true,
          "seenThreadUpdates": {},
          "recentThreads": []
        }
        """.utf8)
        try data.write(to: fileURL)
        let store = NotificationStateStore(fileURL: fileURL)

        let state = try await store.load()

        XCTAssertEqual(state.unreadCount, 0)
    }

    private func makeTemporaryFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "RepoBellTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "state.json", directoryHint: .notDirectory)
    }
}
