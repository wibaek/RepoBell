import Foundation
import UserNotifications
import XCTest
@testable import RepoBell

@MainActor
final class SystemNotificationServiceTests: XCTestCase {
    func testRequestsPermissionOnlyWhenUndetermined() async {
        var requestCount = 0
        let service = SystemNotificationService(
            authorizationStatus: { .notDetermined },
            requestAuthorization: {
                requestCount += 1
                return true
            },
            addRequest: { _ in }
        )

        let state = await service.requestPermission()

        XCTAssertEqual(state, .authorized)
        XCTAssertEqual(requestCount, 1)
    }

    func testDeliversSafeGitHubThreadWithStableRoutingMetadata() async {
        var requests: [UNNotificationRequest] = []
        let service = SystemNotificationService(
            authorizationStatus: { .authorized },
            requestAuthorization: { true },
            addRequest: { requests.append($0) }
        )
        let thread = makeThread(
            id: "42",
            webURL: URL(string: "https://github.com/wibaek/RepoBell/issues/42")!
        )

        let deliveredCount = await service.deliver([thread])

        XCTAssertEqual(deliveredCount, 1)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].identifier, "repobell.42.100000")
        XCTAssertEqual(requests[0].content.title, "wibaek/RepoBell")
        XCTAssertEqual(requests[0].content.body, "Notification 42")
        XCTAssertEqual(
            requests[0].content.userInfo[RepoBellNotificationUserInfoKey.threadID] as? String,
            "42"
        )
        XCTAssertEqual(
            requests[0].content.userInfo[RepoBellNotificationUserInfoKey.webURL] as? String,
            "https://github.com/wibaek/RepoBell/issues/42"
        )
    }

    func testDeniedPermissionAndUnsafeURLDoNotScheduleNotifications() async {
        var requestCount = 0
        let deniedService = SystemNotificationService(
            authorizationStatus: { .denied },
            requestAuthorization: { true },
            addRequest: { _ in requestCount += 1 }
        )
        let unsafeThread = makeThread(
            id: "42",
            webURL: URL(string: "https://example.com/wibaek/RepoBell/issues/42")!
        )

        let deniedCount = await deniedService.deliver([unsafeThread])
        XCTAssertEqual(deniedCount, 0)
        XCTAssertEqual(requestCount, 0)

        let authorizedService = SystemNotificationService(
            authorizationStatus: { .authorized },
            requestAuthorization: { true },
            addRequest: { _ in requestCount += 1 }
        )
        let unsafeCount = await authorizedService.deliver([unsafeThread])
        XCTAssertEqual(unsafeCount, 0)
        XCTAssertEqual(requestCount, 0)
    }

    func testResponseTargetRejectsExternalURLAndInvalidThreadID() {
        XCTAssertNil(NotificationResponseTarget(userInfo: [
            RepoBellNotificationUserInfoKey.threadID: "42",
            RepoBellNotificationUserInfoKey.webURL: "https://example.com/42",
        ]))
        XCTAssertNil(NotificationResponseTarget(userInfo: [
            RepoBellNotificationUserInfoKey.threadID: "../42",
            RepoBellNotificationUserInfoKey.webURL: "https://github.com/wibaek/RepoBell/issues/42",
        ]))
    }

    private func makeThread(id: String, webURL: URL) -> GitHubNotificationThread {
        GitHubNotificationThread(
            id: id,
            repositoryFullName: "wibaek/RepoBell",
            title: "Notification \(id)",
            subjectType: .issue,
            reason: "subscribed",
            unread: true,
            updatedAt: Date(timeIntervalSince1970: 100),
            subjectAPIURL: nil,
            latestCommentAPIURL: nil,
            webURL: webURL
        )
    }
}
