import Foundation

enum PreferenceKey {
    static let markAsReadOnOpen = "markAsReadOnOpen"
    static let recentNotificationLimit = "recentNotificationLimit"
}

enum RepoBellPreferences {
    static let defaultRecentNotificationLimit = 10
    static let recentNotificationLimits = [5, 10, 20, 50]
    static let maximumRecentNotificationLimit = 50
    static let defaultMarkAsReadOnOpen = true

    static func registerDefaults(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            PreferenceKey.markAsReadOnOpen: defaultMarkAsReadOnOpen,
            PreferenceKey.recentNotificationLimit: defaultRecentNotificationLimit,
        ])
    }

    static func validatedRecentNotificationLimit(_ value: Int) -> Int {
        recentNotificationLimits.contains(value) ? value : defaultRecentNotificationLimit
    }
}
