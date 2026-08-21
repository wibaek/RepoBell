import SwiftUI

struct SettingsView: View {
    @AppStorage(PreferenceKey.recentNotificationLimit)
    private var recentNotificationLimit = 10

    @AppStorage(PreferenceKey.markAsReadOnOpen)
    private var markAsReadOnOpen = true

    var body: some View {
        TabView {
            Form {
                Picker("Recent notifications", selection: $recentNotificationLimit) {
                    Text("5").tag(5)
                    Text("10").tag(10)
                    Text("20").tag(20)
                }

                Toggle("Mark as read when opened", isOn: $markAsReadOnOpen)
            }
            .formStyle(.grouped)
            .tabItem {
                Label("General", systemImage: "gearshape")
            }
        }
        .frame(width: 440, height: 220)
        .scenePadding()
    }
}
