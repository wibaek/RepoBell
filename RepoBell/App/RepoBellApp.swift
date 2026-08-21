import SwiftUI

@main
@MainActor
struct RepoBellApp: App {
    @State private var appStore = AppStore()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(appStore: appStore)
        } label: {
            Label("RepoBell", systemImage: appStore.pollingStatus.systemImage)
                .task {
                    await appStore.start()
                }
        }

        Settings {
            SettingsView()
        }
    }
}
