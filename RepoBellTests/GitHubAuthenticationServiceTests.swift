import Foundation
import XCTest
@testable import RepoBell

final class GitHubAuthenticationServiceTests: XCTestCase {
    func testProcessRunnerCapturesCommandOutput() async throws {
        let result = try await ProcessRunner().run(
            executableURL: URL(fileURLWithPath: "/usr/bin/printf"),
            arguments: ["%s", "RepoBell"]
        )

        XCTAssertEqual(result.standardOutput, Data("RepoBell".utf8))
        XCTAssertTrue(result.standardError.isEmpty)
        XCTAssertEqual(result.exitCode, 0)
    }

    func testCancellationStopsRunningCommand() async throws {
        let marker = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        let task = Task {
            try await ProcessRunner().run(
                executableURL: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "echo $$ > \"$1\"; exec /bin/sleep 10", "test", marker.path]
            )
        }
        defer { task.cancel() }
        var childPID: Int32?
        for _ in 0..<500 {
            if let contents = try? String(contentsOf: marker, encoding: .utf8),
               let pid = Int32(contents.trimmingCharacters(in: .whitespacesAndNewlines)) {
                childPID = pid
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        let pid = try XCTUnwrap(childPID)
        let start = ContinuousClock.now
        task.cancel()
        await XCTAssertThrowsErrorAsync(try await task.value) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertLessThan(start.duration(to: .now), .seconds(5))
        let result = kill(pid, 0)
        let code = errno
        XCTAssertEqual(result, -1)
        XCTAssertEqual(code, ESRCH)
    }

    func testTimeoutReportsTransportError() async {
        await XCTAssertThrowsErrorAsync(try await ProcessRunner(timeout: .milliseconds(100)).run(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["5"]
        )) { error in
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
    }

    func testLaunchFailureReturnsError() async {
        await XCTAssertThrowsErrorAsync(try await ProcessRunner().run(
            executableURL: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString),
            arguments: []
        )) { error in
            XCTAssertFalse(error is CancellationError)
        }
    }

    func testReturnsAuthenticatedAccountFromActiveGitHubLogin() async throws {
        let runner = StubCommandRunner(results: [
            CommandResult(
                standardOutput: Data("wibaek\n".utf8),
                standardError: Data(),
                exitCode: 0
            ),
        ])
        let service = makeService(runner: runner)

        let account = try await service.authenticatedAccount()

        XCTAssertEqual(account, GitHubAccount(login: "wibaek"))
        let invocations = await runner.invocations
        XCTAssertEqual(invocations.count, 1)
        XCTAssertEqual(invocations.first?.arguments, ["api", "user", "--jq", ".login"])
    }

    func testMapsAuthenticationExitCodeWithoutInspectingErrorText() async {
        let runner = StubCommandRunner(results: [
            CommandResult(
                standardOutput: Data(),
                standardError: Data("authentication required".utf8),
                exitCode: 4
            ),
        ])
        let service = makeService(runner: runner)

        await XCTAssertThrowsErrorAsync(try await service.authenticatedAccount()) { error in
            XCTAssertEqual(error as? GitHubAuthenticationError, .authenticationRequired)
        }
    }

    func testMapsOtherCommandFailuresToRequestFailure() async {
        let runner = StubCommandRunner(results: [
            CommandResult(
                standardOutput: Data(),
                standardError: Data("network unavailable".utf8),
                exitCode: 1
            ),
        ])
        let service = makeService(runner: runner)

        await XCTAssertThrowsErrorAsync(try await service.authenticatedAccount()) { error in
            XCTAssertEqual(error as? GitHubAuthenticationError, .requestFailed)
        }
    }

    func testReportsMissingGitHubCLI() async {
        let runner = StubCommandRunner(results: [])
        let client = GitHubCLIClient(runner: runner, executableURL: nil)
        let service = GitHubAuthenticationService(client: client)

        await XCTAssertThrowsErrorAsync(try await service.authenticatedAccount()) { error in
            XCTAssertEqual(error as? GitHubAuthenticationError, .cliUnavailable)
        }
        let invocations = await runner.invocations
        XCTAssertTrue(invocations.isEmpty)
    }

    func testPreservesCommandCancellation() async {
        let client = GitHubCLIClient(
            runner: CancellingCommandRunner(),
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/gh")
        )
        let service = GitHubAuthenticationService(client: client)

        await XCTAssertThrowsErrorAsync(try await service.authenticatedAccount()) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }

    private func makeService(runner: StubCommandRunner) -> GitHubAuthenticationService {
        let client = GitHubCLIClient(
            runner: runner,
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/gh")
        )
        return GitHubAuthenticationService(client: client)
    }
}

private struct CancellingCommandRunner: CommandRunning {
    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
        throw CancellationError()
    }
}

private struct CommandInvocation: Equatable, Sendable {
    let executableURL: URL
    let arguments: [String]
}

private actor StubCommandRunner: CommandRunning {
    private var results: [CommandResult]
    private(set) var invocations: [CommandInvocation] = []

    init(results: [CommandResult]) {
        self.results = results
    }

    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
        invocations.append(CommandInvocation(executableURL: executableURL, arguments: arguments))
        return results.removeFirst()
    }
}

private func XCTAssertThrowsErrorAsync<T>(
    _ expression: @autoclosure () async throws -> T,
    _ errorHandler: (Error) -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        _ = try await expression()
        XCTFail("Expected expression to throw", file: file, line: line)
    } catch {
        errorHandler(error)
    }
}
