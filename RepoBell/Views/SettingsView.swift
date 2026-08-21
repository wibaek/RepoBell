import SwiftUI

struct SettingsView: View {
    let appStore: AppStore

    @AppStorage(PreferenceKey.recentNotificationLimit)
    private var recentNotificationLimit = RepoBellPreferences.defaultRecentNotificationLimit

    @AppStorage(PreferenceKey.markAsReadOnOpen)
    private var markAsReadOnOpen = RepoBellPreferences.defaultMarkAsReadOnOpen

    var body: some View {
        TabView {
            Form {
                Section("Notifications") {
                    Picker("Recent notifications", selection: recentLimitBinding) {
                        ForEach(RepoBellPreferences.recentNotificationLimits, id: \.self) { limit in
                            Text("\(limit)").tag(limit)
                        }
                    }

                    Toggle(
                        "Mark GitHub thread as read after opening",
                        isOn: $markAsReadOnOpen
                    )

                    LabeledContent(
                        "System notifications",
                        value: appStore.notificationPermission.title
                    )
                }

                Section("GitHub") {
                    LabeledContent("Account", value: appStore.accountState.title)
                    Text("RepoBell uses the active login from the GitHub CLI (gh).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem {
                Label("General", systemImage: "gearshape")
            }
        }
        .frame(width: 460, height: 300)
        .scenePadding()
    }

    private var recentLimitBinding: Binding<Int> {
        Binding(
            get: {
                RepoBellPreferences.validatedRecentNotificationLimit(recentNotificationLimit)
            },
            set: { recentNotificationLimit = $0 }
        )
    }
}
