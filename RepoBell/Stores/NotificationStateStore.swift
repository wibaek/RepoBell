import Foundation

enum NotificationStateStoreError: Error, Equatable {
    case unsupportedSchema(Int)
}

actor NotificationStateStore {
    private let fileURL: URL
    private let fileManager: FileManager

    init(
        fileURL: URL = NotificationStateStore.defaultFileURL(),
        fileManager: FileManager = .default
    ) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    func load() throws -> NotificationState {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return .empty
        }

        let data = try Data(contentsOf: fileURL)
        let state = try makeDecoder().decode(NotificationState.self, from: data)

        guard state.schemaVersion == NotificationState.currentSchemaVersion else {
            throw NotificationStateStoreError.unsupportedSchema(state.schemaVersion)
        }

        return state
    }

    func save(_ state: NotificationState) throws {
        try fileManager.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let data = try makeEncoder().encode(state)
        try data.write(to: fileURL, options: .atomic)
    }

    static func defaultFileURL(fileManager: FileManager = .default) -> URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "RepoBell", directoryHint: .isDirectory)
            .appending(path: "notification-state.json", directoryHint: .notDirectory)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}
