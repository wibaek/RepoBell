import AppKit
import SwiftUI

struct MenuBarContentView: View {
    let appStore: AppStore

    @AppStorage(PreferenceKey.recentNotificationLimit)
    private var recentNotificationLimit = RepoBellPreferences.defaultRecentNotificationLimit

    @AppStorage(PreferenceKey.markAsReadOnOpen)
    private var markAsReadOnOpen = RepoBellPreferences.defaultMarkAsReadOnOpen

    @Environment(\.openURL) private var openURL

    private let inboxURL = URL(string: "https://github.com/notifications")!

    var body: some View {
        Text(unreadSummary)
        Text(appStore.accountState.title)
        Text(appStore.pollingSummary)

        Divider()

        if displayedNotifications.isEmpty {
            Text("No recent notifications")
        } else {
            ForEach(displayedNotifications) { thread in
                Button {
                    open(thread)
                } label: {
                    Label(
                        "\(thread.repositoryFullName) — \(thread.title)",
                        systemImage: thread.subjectType.systemImage
                    )
                }
                .disabled(thread.webURL == nil)
            }
        }

        Divider()

        Button("Open GitHub Inbox") {
            openURL(inboxURL)
        }

        Button(appStore.pollingActionTitle) {
            appStore.togglePolling()
        }

        SettingsLink {
            Text("Settings…")
        }

        Divider()

        Button("Quit RepoBell") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var displayedNotifications: ArraySlice<GitHubNotificationThread> {
        appStore.recentNotifications.prefix(
            RepoBellPreferences.validatedRecentNotificationLimit(recentNotificationLimit)
        )
    }

    private var unreadSummary: String {
        let noun = appStore.unreadCount == 1 ? "notification" : "notifications"
        return "\(appStore.unreadCount) unread \(noun)"
    }

    private func open(_ thread: GitHubNotificationThread) {
        guard let webURL = thread.webURL,
              GitHubURLPolicy.isSafeWebURL(webURL),
              NSWorkspace.shared.open(webURL),
              markAsReadOnOpen
        else {
            return
        }

        Task {
            await appStore.markThreadAsRead(thread)
        }
    }
}
