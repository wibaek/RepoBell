import Foundation
import UserNotifications

enum NotificationPermissionState: Equatable {
    case unknown
    case authorized
    case denied

    var title: String {
        switch self {
        case .unknown:
            "Not determined"
        case .authorized:
            "Allowed"
        case .denied:
            "Disabled in System Settings"
        }
    }
}

enum RepoBellNotificationUserInfoKey {
    static let threadID = "repobell.thread-id"
    static let webURL = "repobell.web-url"
}

@MainActor
protocol SystemNotificationDelivering {
    func requestPermission() async -> NotificationPermissionState
    func deliver(_ threads: [GitHubNotificationThread]) async -> Int
}

@MainActor
final class SystemNotificationService: SystemNotificationDelivering {
    private let authorizationStatus: @MainActor () async -> UNAuthorizationStatus
    private let requestAuthorization: @MainActor () async throws -> Bool
    private let addRequest: @MainActor (UNNotificationRequest) async throws -> Void

    convenience init(center: UNUserNotificationCenter = .current()) {
        self.init(
            authorizationStatus: {
                await center.notificationSettings().authorizationStatus
            },
            requestAuthorization: {
                try await center.requestAuthorization(options: [.alert, .sound])
            },
            addRequest: { request in
                try await center.add(request)
            }
        )
    }

    init(
        authorizationStatus: @escaping @MainActor () async -> UNAuthorizationStatus,
        requestAuthorization: @escaping @MainActor () async throws -> Bool,
        addRequest: @escaping @MainActor (UNNotificationRequest) async throws -> Void
    ) {
        self.authorizationStatus = authorizationStatus
        self.requestAuthorization = requestAuthorization
        self.addRequest = addRequest
    }

    func requestPermission() async -> NotificationPermissionState {
        let currentState = await permissionState()
        guard currentState == .unknown else {
            return currentState
        }

        do {
            return try await requestAuthorization() ? .authorized : .denied
        } catch {
            return .unknown
        }
    }

    func deliver(_ threads: [GitHubNotificationThread]) async -> Int {
        guard !threads.isEmpty,
              await permissionState() == .authorized
        else {
            return 0
        }

        var deliveredCount = 0
        for thread in threads {
            guard let request = Self.makeRequest(for: thread) else {
                continue
            }

            do {
                try await addRequest(request)
                deliveredCount += 1
            } catch {
                continue
            }
        }
        return deliveredCount
    }

    private func permissionState() async -> NotificationPermissionState {
        switch await authorizationStatus() {
        case .authorized, .provisional, .ephemeral:
            .authorized
        case .denied:
            .denied
        case .notDetermined:
            .unknown
        @unknown default:
            .unknown
        }
    }

    private static func makeRequest(
        for thread: GitHubNotificationThread
    ) -> UNNotificationRequest? {
        guard let webURL = thread.webURL,
              GitHubURLPolicy.isSafeWebURL(webURL)
        else {
            return nil
        }

        let content = UNMutableNotificationContent()
        content.title = thread.repositoryFullName
        content.body = thread.title
        content.sound = .default
        content.threadIdentifier = "repobell.\(thread.id)"
        content.userInfo = [
            RepoBellNotificationUserInfoKey.threadID: thread.id,
            RepoBellNotificationUserInfoKey.webURL: webURL.absoluteString,
        ]

        let updatedMilliseconds = Int64(
            (thread.updatedAt.timeIntervalSince1970 * 1_000).rounded()
        )
        return UNNotificationRequest(
            identifier: "repobell.\(thread.id).\(updatedMilliseconds)",
            content: content,
            trigger: nil
        )
    }
}
