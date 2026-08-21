import Foundation
import XCTest
@testable import RepoBell

final class NotificationLedgerTests: XCTestCase {
    func testInitialSyncEstablishesBaselineWithoutReportingExistingThreads() {
        let existingThread = makeThread(id: "1", updatedAt: date(100))
        var ledger = NotificationLedger()

        let changedThreads = ledger.ingest([existingThread], recentLimit: 10)

        XCTAssertTrue(changedThreads.isEmpty)
        XCTAssertTrue(ledger.state.hasCompletedInitialSync)
        XCTAssertEqual(ledger.state.seenThreadUpdates["1"], date(100))
        XCTAssertEqual(ledger.state.recentThreads, [existingThread])
    }

    func testNewAndUpdatedVersionsAreReportedOnlyOnce() {
        let baseline = makeThread(id: "1", updatedAt: date(100))
        let newThread = makeThread(id: "2", updatedAt: date(110))
        let updatedThread = makeThread(id: "1", updatedAt: date(120))
        let staleThread = makeThread(id: "1", updatedAt: date(90))
        var ledger = NotificationLedger()

        _ = ledger.ingest([baseline], recentLimit: 10)

        XCTAssertEqual(ledger.ingest([newThread], recentLimit: 10), [newThread])
        XCTAssertTrue(ledger.ingest([newThread], recentLimit: 10).isEmpty)
        XCTAssertEqual(ledger.ingest([updatedThread], recentLimit: 10), [updatedThread])
        XCTAssertTrue(ledger.ingest([staleThread], recentLimit: 10).isEmpty)
        XCTAssertEqual(ledger.state.seenThreadUpdates["1"], date(120))
    }

    func testRecentThreadsAreSortedAndLimited() {
        let oldest = makeThread(id: "1", updatedAt: date(100))
        let newest = makeThread(id: "3", updatedAt: date(300))
        let middle = makeThread(id: "2", updatedAt: date(200))
        var ledger = NotificationLedger()

        _ = ledger.ingest([oldest, newest, middle], recentLimit: 2)

        XCTAssertEqual(ledger.state.recentThreads.map(\.id), ["3", "2"])
    }

    func testDuplicatePersistedThreadsAreMergedWithoutCrashing() {
        let olderVersion = makeThread(id: "1", updatedAt: date(100))
        let newerVersion = makeThread(id: "1", updatedAt: date(200))
        let state = NotificationState(
            hasCompletedInitialSync: true,
            recentThreads: [olderVersion, newerVersion]
        )
        var ledger = NotificationLedger(state: state)

        _ = ledger.ingest([], recentLimit: 10)

        XCTAssertEqual(ledger.state.recentThreads, [newerVersion])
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

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }
}
