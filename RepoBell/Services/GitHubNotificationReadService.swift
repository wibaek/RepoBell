import Foundation

enum GitHubNotificationReadError: Error, Equatable, Sendable {
    case invalidThreadID
    case cliUnavailable
    case authenticationRequired
    case requestFailed
}

protocol GitHubNotificationMarkingRead: Sendable {
    func markThreadAsRead(id: String) async throws
}

struct GitHubNotificationReadService: GitHubNotificationMarkingRead {
    private let client: GitHubCLIClient

    init(client: GitHubCLIClient = GitHubCLIClient()) {
        self.client = client
    }

    func markThreadAsRead(id: String) async throws {
        guard !id.isEmpty,
              id.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 })
        else {
            throw GitHubNotificationReadError.invalidThreadID
        }

        let result: CommandResult
        do {
            result = try await client.run(arguments: [
                "api",
                "--method", "PATCH",
                "notifications/threads/\(id)",
                "-H", "Accept: application/vnd.github+json",
                "-H", "X-GitHub-Api-Version: 2022-11-28",
            ])
        } catch is CancellationError {
            throw CancellationError()
        } catch GitHubCLIError.executableNotFound {
            throw GitHubNotificationReadError.cliUnavailable
        } catch {
            throw GitHubNotificationReadError.requestFailed
        }

        guard result.exitCode == 0 else {
            if result.exitCode == 4 {
                throw GitHubNotificationReadError.authenticationRequired
            }
            throw GitHubNotificationReadError.requestFailed
        }
    }
}
