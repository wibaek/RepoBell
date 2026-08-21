import Foundation

enum GitHubCLIError: Error, Equatable, Sendable {
    case executableNotFound
}

struct GitHubCLIClient: Sendable {
    private let runner: any CommandRunning
    private let executableURL: URL?

    init(
        runner: any CommandRunning = ProcessRunner(),
        executableURL: URL? = GitHubCLIClient.locateExecutable()
    ) {
        self.runner = runner
        self.executableURL = executableURL
    }

    func run(arguments: [String]) async throws -> CommandResult {
        guard let executableURL else {
            throw GitHubCLIError.executableNotFound
        }

        return try await runner.run(executableURL: executableURL, arguments: arguments)
    }

    static func locateExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        var candidatePaths = [
            "/opt/homebrew/bin/gh",
            "/usr/local/bin/gh",
        ]

        if let path = environment["PATH"] {
            candidatePaths.append(contentsOf: path.split(separator: ":").compactMap { directory in
                let directory = String(directory)
                guard directory.hasPrefix("/") else {
                    return nil
                }
                return URL(fileURLWithPath: directory)
                    .appendingPathComponent("gh")
                    .path
            })
        }

        var visitedPaths = Set<String>()
        for path in candidatePaths where visitedPaths.insert(path).inserted {
            if fileManager.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }

        return nil
    }
}
