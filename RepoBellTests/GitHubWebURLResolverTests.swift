import Foundation
import XCTest
@testable import RepoBell

final class GitHubWebURLResolverTests: XCTestCase {
    func testResolvesLatestCommentBeforeSubject() async throws {
        let runner = StubWebURLCommandRunner(results: [
            response(
                status: 200,
                body: "https://github.com/wibaek/RepoBell/issues/1#issuecomment-10\n"
            ),
        ])
        let resolver = makeResolver(runner: runner)
        let thread = makeThread(
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/1"),
            latestCommentAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/comments/10")
        )

        let webURL = try await resolver.resolveWebURL(for: thread)

        XCTAssertEqual(webURL.absoluteString, "https://github.com/wibaek/RepoBell/issues/1#issuecomment-10")
        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, 1)
        XCTAssertTrue(invocations[0].arguments.contains("repos/wibaek/RepoBell/issues/comments/10"))
    }

    func testFallsBackToSubjectWhenLatestCommentNoLongerExists() async throws {
        let runner = StubWebURLCommandRunner(results: [
            response(status: 404, body: "{}", exitCode: 1),
            response(status: 200, body: "https://github.com/wibaek/RepoBell/issues/1\n"),
        ])
        let resolver = makeResolver(runner: runner)
        let thread = makeThread(
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/1"),
            latestCommentAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/comments/10")
        )

        let webURL = try await resolver.resolveWebURL(for: thread)

        XCTAssertEqual(webURL.absoluteString, "https://github.com/wibaek/RepoBell/issues/1")
        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, 2)
    }

    func testReturnsValidatedPersistedWebURLWithoutCallingGitHub() async throws {
        let runner = StubWebURLCommandRunner(results: [])
        let resolver = makeResolver(runner: runner)
        var thread = makeThread(
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/1")
        )
        thread.webURL = URL(string: "https://github.com/wibaek/RepoBell/issues/1")

        let webURL = try await resolver.resolveWebURL(for: thread)

        XCTAssertEqual(webURL, thread.webURL)
        let invocations = await runner.invocations
        XCTAssertTrue(invocations.isEmpty)
    }

    func testCachesResolvedURLByAPIURL() async throws {
        let runner = StubWebURLCommandRunner(results: [
            response(status: 200, body: "https://github.com/wibaek/RepoBell/issues/1\n"),
        ])
        let resolver = makeResolver(runner: runner)
        let thread = makeThread(
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/1")
        )

        _ = try await resolver.resolveWebURL(for: thread)
        _ = try await resolver.resolveWebURL(for: thread)

        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, 1)
    }

    func testCacheEvictsOldestURLAndRetainsRecentURLs() async throws {
        let limit = 2 * RepoBellPreferences.maximumRecentNotificationLimit
        let runner = StubWebURLCommandRunner(results: Array(
            repeating: response(status: 200, body: "https://github.com/wibaek/RepoBell/issues/1"),
            count: limit + 3
        ))
        let resolver = makeResolver(runner: runner)
        let threads = (0...limit).map { index in
            makeThread(subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/\(index)"))
        }
        for thread in threads {
            _ = try await resolver.resolveWebURL(for: thread)
        }
        _ = try await resolver.resolveWebURL(for: threads[limit])
        _ = try await resolver.resolveWebURL(for: threads[0])

        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, limit + 2)
        XCTAssertTrue(invocations.last?.arguments.contains("repos/wibaek/RepoBell/issues/0") == true)
    }

    func testRejectsNonGitHubAPIURLWithoutExecutingIt() async {
        let runner = StubWebURLCommandRunner(results: [])
        let resolver = makeResolver(runner: runner)
        let thread = makeThread(subjectAPIURL: URL(string: "https://example.com/steal"))

        await XCTAssertThrowsWebURLResolutionError(
            try await resolver.resolveWebURL(for: thread),
            equals: .resourceUnavailable
        )
        let invocations = await runner.invocations
        XCTAssertTrue(invocations.isEmpty)
    }

    func testRejectsResolvedURLOutsideGitHub() async {
        let runner = StubWebURLCommandRunner(results: [
            response(status: 200, body: "https://example.com/steal\n"),
        ])
        let resolver = makeResolver(runner: runner)
        let thread = makeThread(
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/1")
        )

        await XCTAssertThrowsWebURLResolutionError(
            try await resolver.resolveWebURL(for: thread),
            equals: .invalidResponse
        )
    }

    func testMapsAuthenticationExitWithoutHTTPResponse() async {
        let runner = StubWebURLCommandRunner(results: [
            CommandResult(standardOutput: Data(), standardError: Data(), exitCode: 4),
        ])
        let resolver = makeResolver(runner: runner)
        let thread = makeThread(
            subjectAPIURL: URL(string: "https://api.github.com/repos/wibaek/RepoBell/issues/1")
        )

        await XCTAssertThrowsWebURLResolutionError(
            try await resolver.resolveWebURL(for: thread),
            equals: .authenticationRequired
        )
    }

    private func makeResolver(runner: StubWebURLCommandRunner) -> GitHubWebURLResolver {
        GitHubWebURLResolver(
            client: GitHubCLIClient(
                runner: runner,
                executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/gh")
            )
        )
    }
}

private struct WebURLCommandInvocation: Equatable, Sendable {
    let executableURL: URL
    let arguments: [String]
}

private actor StubWebURLCommandRunner: CommandRunning {
    private var results: [CommandResult]
    private(set) var invocations: [WebURLCommandInvocation] = []

    init(results: [CommandResult]) {
        self.results = results
    }

    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
        invocations.append(.init(executableURL: executableURL, arguments: arguments))
        return results.removeFirst()
    }
}

private func response(
    status: Int,
    body: String,
    exitCode: Int32 = 0
) -> CommandResult {
    let output = "HTTP/2.0 \(status) Status\r\nContent-Type: application/json\r\n\r\n\(body)"
    return CommandResult(
        standardOutput: Data(output.utf8),
        standardError: Data(),
        exitCode: exitCode
    )
}

private func makeThread(
    subjectAPIURL: URL?,
    latestCommentAPIURL: URL? = nil
) -> GitHubNotificationThread {
    GitHubNotificationThread(
        id: "101",
        repositoryFullName: "wibaek/RepoBell",
        title: "Notification",
        subjectType: .issue,
        reason: "subscribed",
        unread: true,
        updatedAt: Date(timeIntervalSince1970: 100),
        subjectAPIURL: subjectAPIURL,
        latestCommentAPIURL: latestCommentAPIURL,
        webURL: nil
    )
}

private func XCTAssertThrowsWebURLResolutionError<T>(
    _ expression: @autoclosure () async throws -> T,
    equals expectedError: GitHubWebURLResolutionError,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        _ = try await expression()
        XCTFail("Expected expression to throw", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? GitHubWebURLResolutionError, expectedError, file: file, line: line)
    }
}
