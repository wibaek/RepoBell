import AppKit
import UserNotifications

struct NotificationResponseTarget: Equatable, Sendable {
    let threadID: String
    let webURL: URL

    init?(userInfo: [AnyHashable: Any]) {
        guard let threadID = userInfo[RepoBellNotificationUserInfoKey.threadID] as? String,
              !threadID.isEmpty,
              threadID.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
              let webURLString = userInfo[RepoBellNotificationUserInfoKey.webURL] as? String,
              let webURL = URL(string: webURLString),
              GitHubURLPolicy.isSafeWebURL(webURL)
        else {
            return nil
        }

        self.threadID = threadID
        self.webURL = webURL
    }
}

final class RepoBellAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let notificationCenter: UNUserNotificationCenter
    private let readService: any GitHubNotificationMarkingRead

    override convenience init() {
        self.init(
            notificationCenter: .current(),
            readService: GitHubNotificationReadService()
        )
    }

    init(
        notificationCenter: UNUserNotificationCenter,
        readService: any GitHubNotificationMarkingRead
    ) {
        self.notificationCenter = notificationCenter
        self.readService = readService
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        notificationCenter.delegate = self
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let target = NotificationResponseTarget(
                  userInfo: response.notification.request.content.userInfo
              )
        else {
            return
        }

        let didOpen = await MainActor.run {
            NSWorkspace.shared.open(target.webURL)
        }
        guard didOpen else {
            return
        }

        guard UserDefaults.standard.bool(forKey: PreferenceKey.markAsReadOnOpen) else {
            return
        }

        try? await readService.markThreadAsRead(id: target.threadID)
    }
}
