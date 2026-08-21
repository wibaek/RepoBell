import SwiftUI

struct SettingsView: View {
    let appStore: AppStore

    @Environment(\.scenePhase) private var scenePhase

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

                Section("Startup") {
                    Toggle("Launch RepoBell at login", isOn: launchAtLoginBinding)
                        .disabled(appStore.launchAtLoginState == .unavailable)

                    LabeledContent(
                        "Login item",
                        value: appStore.launchAtLoginState.title
                    )

                    if appStore.launchAtLoginState == .requiresApproval {
                        Text("Allow RepoBell in System Settings to finish enabling it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Button("Open Login Items Settings") {
                            appStore.openLoginItemsSettings()
                        }
                    }

                    if let issue = appStore.launchAtLoginIssue {
                        Text(issue.title)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .tabItem {
                Label("General", systemImage: "gearshape")
            }
        }
        .frame(width: 460, height: 410)
        .scenePadding()
        .onAppear {
            appStore.refreshLaunchAtLoginState()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                appStore.refreshLaunchAtLoginState()
            }
        }
    }

    private var recentLimitBinding: Binding<Int> {
        Binding(
            get: {
                RepoBellPreferences.validatedRecentNotificationLimit(recentNotificationLimit)
            },
            set: { recentNotificationLimit = $0 }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { appStore.launchAtLoginState.isRequested },
            set: { appStore.setLaunchAtLoginEnabled($0) }
        )
    }
}
