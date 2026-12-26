import Foundation
import XCTest
@testable import RepoBell

final class GitHubNotificationsServiceTests: XCTestCase {
    func testDecodesUpdatedNotificationsAndSendsConditionalHeader() async throws {
        let runner = StubNotificationsCommandRunner(results: [
            result(
                status: 200,
                headers: [
                    "Last-Modified": "Fri, 21 Aug 2026 06:43:20 GMT",
                    "X-Poll-Interval": "75",
                ],
                body: notificationJSON(id: "101", type: "PullRequest")
            ),
        ])
        let service = makeService(runner: runner)

        let fetchResult = try await service.fetchNotifications(
            ifModifiedSince: "Fri, 21 Aug 2026 06:40:00 GMT"
        )

        guard case let .updated(threads, lastModified, pollInterval) = fetchResult else {
            return XCTFail("Expected updated notifications")
        }
        XCTAssertEqual(lastModified, "Fri, 21 Aug 2026 06:43:20 GMT")
        XCTAssertEqual(pollInterval, 75)
        XCTAssertEqual(threads.count, 1)
        XCTAssertEqual(threads[0].id, "101")
        XCTAssertEqual(threads[0].repositoryFullName, "wibaek/RepoBell")
        XCTAssertEqual(threads[0].subjectType, .pullRequest)

        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, 1)
        XCTAssertTrue(invocations[0].arguments.contains("If-Modified-Since: Fri, 21 Aug 2026 06:40:00 GMT"))
    }

    func testDecodesMixedTimestampPrecisionOnOnePage() async throws {
        let body = ["20Z", "20.125Z", "21Z"].enumerated().map { index, time in
            notificationJSON(id: String(index), type: "Issue")
                .dropFirst().dropLast()
                .replacingOccurrences(of: "20Z", with: time)
        }.joined(separator: ",")
        let runner = StubNotificationsCommandRunner(results: [
            result(status: 200, headers: [:], body: "[\(body)]"),
        ])
        let response = try await makeService(runner: runner).fetchNotifications(ifModifiedSince: nil)

        guard case let .updated(threads, _, _) = response, threads.count == 3 else {
            return XCTFail("Expected three notifications")
        }
        XCTAssertEqual(threads[1].updatedAt.timeIntervalSince(threads[0].updatedAt), 0.125, accuracy: 0.001)
        XCTAssertEqual(threads[2].updatedAt.timeIntervalSince(threads[0].updatedAt), 1)
    }

    func testRejectsMalformedTimestamp() async {
        let body = notificationJSON(id: "1", type: "Issue")
            .replacingOccurrences(of: "2026-08-21T06:43:20Z", with: "invalid")
        let runner = StubNotificationsCommandRunner(results: [
            result(status: 200, headers: [:], body: body),
        ])
        await XCTAssertThrowsNotificationsError(
            try await makeService(runner: runner).fetchNotifications(ifModifiedSince: nil),
            equals: .invalidResponse
        )
    }

    func testTreats304ExitFailureAsNotModified() async throws {
        let runner = StubNotificationsCommandRunner(results: [
            result(
                status: 304,
                headers: ["X-Poll-Interval": "60"],
                body: "",
                exitCode: 1
            ),
        ])
        let service = makeService(runner: runner)

        let fetchResult = try await service.fetchNotifications(ifModifiedSince: "previous")

        XCTAssertEqual(fetchResult, .notModified(pollInterval: 60))
    }

    func testFollowsValidatedPaginationWithoutRepeatingConditionalHeader() async throws {
        let nextURL = "https://api.github.com/notifications?per_page=50&page=2"
        let runner = StubNotificationsCommandRunner(results: [
            result(
                status: 200,
                headers: [
                    "Last-Modified": "Fri, 21 Aug 2026 06:43:20 GMT",
                    "Link": "<\(nextURL)>; rel=\"next\"",
                ],
                body: notificationJSON(id: "101", type: "Issue")
            ),
            result(
                status: 200,
                headers: [:],
                body: notificationJSON(id: "102", type: "Discussion")
            ),
        ])
        let service = makeService(runner: runner)

        let fetchResult = try await service.fetchNotifications(ifModifiedSince: "previous")

        guard case let .updated(threads, _, _) = fetchResult else {
            return XCTFail("Expected updated notifications")
        }
        XCTAssertEqual(threads.map(\.id), ["101", "102"])

        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, 2)
        XCTAssertTrue(invocations[1].arguments.contains("notifications?per_page=50&page=2"))
        XCTAssertFalse(invocations[1].arguments.contains(where: { $0.hasPrefix("If-Modified-Since:") }))
    }

    func testMaps429RetryAfterSeconds() async {
        let runner = StubNotificationsCommandRunner(results: [
            result(
                status: 429,
                headers: ["Retry-After": "120"],
                body: "{}",
                exitCode: 1
            ),
        ])
        let service = makeService(runner: runner)

        await XCTAssertThrowsNotificationsError(
            try await service.fetchNotifications(ifModifiedSince: nil),
            equals: .rateLimited(retryAfter: 120)
        )
    }

    func testMaps403WithoutRateLimitHeadersToPermissionDenied() async {
        let runner = StubNotificationsCommandRunner(results: [
            result(status: 403, headers: [:], body: "{}", exitCode: 1),
        ])
        let service = makeService(runner: runner)

        await XCTAssertThrowsNotificationsError(
            try await service.fetchNotifications(ifModifiedSince: nil),
            equals: .permissionDenied
        )
    }

    func testUsesRateLimitResetWhenRetryAfterIsMissing() async {
        let runner = StubNotificationsCommandRunner(results: [
            result(
                status: 403,
                headers: [
                    "X-RateLimit-Remaining": "0",
                    "X-RateLimit-Reset": "1120",
                ],
                body: "{}",
                exitCode: 1
            ),
        ])
        let service = makeService(
            runner: runner,
            now: { Date(timeIntervalSince1970: 1000) }
        )

        await XCTAssertThrowsNotificationsError(
            try await service.fetchNotifications(ifModifiedSince: nil),
            equals: .rateLimited(retryAfter: 120)
        )
    }

    func testMapsAuthenticationExitWithoutHTTPResponse() async {
        let runner = StubNotificationsCommandRunner(results: [
            CommandResult(standardOutput: Data(), standardError: Data(), exitCode: 4),
        ])
        let service = makeService(runner: runner)

        await XCTAssertThrowsNotificationsError(
            try await service.fetchNotifications(ifModifiedSince: nil),
            equals: .authenticationRequired
        )
    }

    func testRejectsPaginationOutsideGitHubNotificationsEndpoint() async {
        let runner = StubNotificationsCommandRunner(results: [
            result(
                status: 200,
                headers: ["Link": "<https://example.com/notifications?page=2>; rel=\"next\""],
                body: notificationJSON(id: "101", type: "Issue")
            ),
        ])
        let service = makeService(runner: runner)

        await XCTAssertThrowsNotificationsError(
            try await service.fetchNotifications(ifModifiedSince: nil),
            equals: .invalidResponse
        )
    }

    private func makeService(
        runner: StubNotificationsCommandRunner,
        now: @escaping @Sendable () -> Date = Date.init
    ) -> GitHubNotificationsService {
        GitHubNotificationsService(
            client: GitHubCLIClient(
                runner: runner,
                executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/gh")
            ),
            now: now
        )
    }
}

private struct NotificationsCommandInvocation: Equatable, Sendable {
    let executableURL: URL
    let arguments: [String]
}

private actor StubNotificationsCommandRunner: CommandRunning {
    private var results: [CommandResult]
    private(set) var invocations: [NotificationsCommandInvocation] = []

    init(results: [CommandResult]) {
        self.results = results
    }

    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
        invocations.append(.init(executableURL: executableURL, arguments: arguments))
        return results.removeFirst()
    }
}

private func result(
    status: Int,
    headers: [String: String],
    body: String,
    exitCode: Int32 = 0
) -> CommandResult {
    var lines = ["HTTP/2.0 \(status) Status"]
    lines.append(contentsOf: headers.map { "\($0.key): \($0.value)" })
    lines.append("")
    lines.append(body)
    return CommandResult(
        standardOutput: Data(lines.joined(separator: "\r\n").utf8),
        standardError: Data(),
        exitCode: exitCode
    )
}

private func notificationJSON(id: String, type: String) -> String {
    """
    [{
      "id": "\(id)",
      "repository": { "full_name": "wibaek/RepoBell" },
      "subject": {
        "title": "Notification \(id)",
        "url": "https://api.github.com/repos/wibaek/RepoBell/issues/1",
        "latest_comment_url": null,
        "type": "\(type)"
      },
      "reason": "subscribed",
      "unread": true,
      "updated_at": "2026-08-21T06:43:20Z"
    }]
    """
}

private func XCTAssertThrowsNotificationsError<T>(
    _ expression: @autoclosure () async throws -> T,
    equals expectedError: GitHubNotificationsError,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        _ = try await expression()
        XCTFail("Expected expression to throw", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? GitHubNotificationsError, expectedError, file: file, line: line)
    }
}
