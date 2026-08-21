import XCTest
@testable import RepoBell

@MainActor
final class AppStoreTests: XCTestCase {
    func testTogglePollingPausesAndResumes() {
        let store = AppStore()

        store.togglePolling()
        XCTAssertEqual(store.pollingStatus, .paused)
        XCTAssertEqual(store.pollingActionTitle, "Resume Polling")

        store.togglePolling()
        XCTAssertEqual(store.pollingStatus, .ready)
        XCTAssertEqual(store.pollingActionTitle, "Pause Polling")
    }
}
