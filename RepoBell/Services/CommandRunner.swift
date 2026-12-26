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
    private let timeout: Duration

    init(timeout: Duration = .seconds(60)) {
        self.timeout = timeout
    }

    func run(executableURL: URL, arguments: [String]) async throws -> CommandResult {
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

        try await CommandProcess(process: process).run(timeout: timeout)

        try standardOutputHandle.close()
        try standardErrorHandle.close()
        try Task.checkCancellation()

        return try CommandResult(
            standardOutput: Data(contentsOf: standardOutputURL),
            standardError: Data(contentsOf: standardErrorURL),
            exitCode: process.terminationStatus
        )
    }
}

private actor CommandProcess {
    private let process: Process
    private var timedOut = false

    init(process: Process) {
        self.process = process
    }

    func run(timeout: Duration) async throws {
        let timer = Task {
            try await Task.sleep(for: timeout)
            guard process.isRunning else { return }
            timedOut = true
            process.terminate()
        }
        defer { timer.cancel() }

        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in
                    continuation.resume()
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            Task { await self.stop() }
        }

        try Task.checkCancellation()
        if timedOut {
            throw URLError(.timedOut)
        }
    }

    private func stop() {
        if process.isRunning {
            process.terminate()
        }
    }
}
