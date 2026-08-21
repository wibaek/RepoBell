import SwiftUI

@main
@MainActor
struct RepoBellApp: App {
    @NSApplicationDelegateAdaptor(RepoBellAppDelegate.self) private var appDelegate
    @State private var appStore = AppStore()

    init() {
        RepoBellPreferences.registerDefaults()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(appStore: appStore)
        } label: {
            Image(systemName: appStore.menuBarSystemImage)
                .accessibilityLabel(appStore.menuBarAccessibilityLabel)
                .task {
                    await appStore.start()
                }
        }

        Settings {
            SettingsView(appStore: appStore)
        }
    }
}
