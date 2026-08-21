import Foundation

enum GitHubAuthenticationError: Error, Equatable, Sendable {
    case cliUnavailable
    case authenticationRequired
    case requestFailed
    case invalidResponse
}

protocol GitHubAuthenticating: Sendable {
    func authenticatedAccount() async throws -> GitHubAccount
}

struct GitHubAuthenticationService: GitHubAuthenticating {
    private let client: GitHubCLIClient

    init(client: GitHubCLIClient = GitHubCLIClient()) {
        self.client = client
    }

    func authenticatedAccount() async throws -> GitHubAccount {
        let result: CommandResult
        do {
            result = try await client.run(arguments: ["api", "user", "--jq", ".login"])
        } catch is CancellationError {
            throw CancellationError()
        } catch GitHubCLIError.executableNotFound {
            throw GitHubAuthenticationError.cliUnavailable
        } catch {
            throw GitHubAuthenticationError.requestFailed
        }

        switch result.exitCode {
        case 0:
            break
        case 4:
            throw GitHubAuthenticationError.authenticationRequired
        default:
            throw GitHubAuthenticationError.requestFailed
        }

        guard let output = String(data: result.standardOutput, encoding: .utf8) else {
            throw GitHubAuthenticationError.invalidResponse
        }

        let login = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !login.isEmpty, !login.contains(where: \Character.isWhitespace) else {
            throw GitHubAuthenticationError.invalidResponse
        }

        return GitHubAccount(login: login)
    }
}
