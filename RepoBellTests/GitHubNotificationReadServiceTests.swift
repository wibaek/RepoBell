import Foundation
import XCTest
@testable import RepoBell

final class GitHubNotificationReadServiceTests: XCTestCase {
    func testMarksNumericThreadAsReadWithPatchEndpoint() async throws {
        let runner = ReadServiceCommandRunner(result: CommandResult(
            standardOutput: Data(),
            standardError: Data(),
            exitCode: 0
        ))
        let service = makeService(runner: runner)

        try await service.markThreadAsRead(id: "12345")

        let arguments = await runner.arguments
        XCTAssertEqual(arguments, [
            "api",
            "--method", "PATCH",
            "notifications/threads/12345",
            "-H", "Accept: application/vnd.github+json",
            "-H", "X-GitHub-Api-Version: 2022-11-28",
        ])
    }

    func testRejectsInvalidThreadIDWithoutCallingCLI() async {
        let runner = ReadServiceCommandRunner(result: CommandResult(
            standardOutput: Data(),
            standardError: Data(),
            exitCode: 0
        ))
        let service = makeService(runner: runner)

        do {
            try await service.markThreadAsRead(id: "../123")
            XCTFail("Expected invalid thread ID")
        } catch let error as GitHubNotificationReadError {
            XCTAssertEqual(error, .invalidThreadID)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        let arguments = await runner.arguments
        XCTAssertNil(arguments)
    }

    func testMapsAuthenticationExitCode() async {
        let runner = ReadServiceCommandRunner(result: CommandResult(
            standardOutput: Data(),
            standardError: Data(),
            exitCode: 4
        ))
        let service = makeService(runner: runner)

        do {
            try await service.markThreadAsRead(id: "123")
            XCTFail("Expected authentication failure")
        } catch let error as GitHubNotificationReadError {
            XCTAssertEqual(error, .authenticationRequired)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    private func makeService(
        runner: ReadServiceCommandRunner
    ) -> GitHubNotificationReadService {
        GitHubNotificationReadService(client: GitHubCLIClient(
            runner: runner,
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/gh")
        ))
    }
}

private actor ReadServiceCommandRunner: CommandRunning {
    let result: CommandResult
    private(set) var arguments: [String]?

    init(result: CommandResult) {
        self.result = result
    }

    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
        self.arguments = arguments
        return result
    }
}
