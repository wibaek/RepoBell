import AppKit
import SwiftUI

struct MenuBarContentView: View {
    let appStore: AppStore

    @Environment(\.openURL) private var openURL

    private let inboxURL = URL(string: "https://github.com/notifications")!

    var body: some View {
        Text(appStore.accountState.title)
            .task {
                await appStore.refreshAuthentication()
            }
        Text(appStore.pollingStatus.title)
        Text("\(appStore.unreadCount) unread")

        Divider()

        Button("No recent notifications") {}
            .disabled(true)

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
}
