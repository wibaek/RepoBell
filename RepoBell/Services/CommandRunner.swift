import Foundation

struct CommandResult: Equatable, Sendable {
    let standardOutput: Data
    let standardError: Data
    let exitCode: Int32
}

protocol CommandRunning: Sendable {
    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult
}

struct ProcessRunner: CommandRunning {
    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
        try await Task.detached(priority: .utility) {
            try Task.checkCancellation()

            let fileManager = FileManager.default
            let outputDirectory = fileManager.temporaryDirectory
                .appendingPathComponent("RepoBell-Command-\(UUID().uuidString)", isDirectory: true)
            let standardOutputURL = outputDirectory.appendingPathComponent("stdout")
            let standardErrorURL = outputDirectory.appendingPathComponent("stderr")

            try fileManager.createDirectory(
                at: outputDirectory,
                withIntermediateDirectories: true
            )
            defer {
                try? fileManager.removeItem(at: outputDirectory)
            }

            guard fileManager.createFile(atPath: standardOutputURL.path, contents: nil),
                  fileManager.createFile(atPath: standardErrorURL.path, contents: nil)
            else {
                throw CocoaError(.fileWriteUnknown)
            }

            let standardOutputHandle = try FileHandle(forWritingTo: standardOutputURL)
            let standardErrorHandle = try FileHandle(forWritingTo: standardErrorURL)
            defer {
                try? standardOutputHandle.close()
                try? standardErrorHandle.close()
            }

            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.standardOutput = standardOutputHandle
            process.standardError = standardErrorHandle

            try process.run()
            process.waitUntilExit()

            try standardOutputHandle.close()
            try standardErrorHandle.close()
            try Task.checkCancellation()

            return try CommandResult(
                standardOutput: Data(contentsOf: standardOutputURL),
                standardError: Data(contentsOf: standardErrorURL),
                exitCode: process.terminationStatus
            )
        }.value
    }
}
