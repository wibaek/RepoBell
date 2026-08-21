import ServiceManagement

enum LaunchAtLoginState: Equatable {
    case disabled
    case enabled
    case requiresApproval
    case unavailable

    var isRequested: Bool {
        switch self {
        case .enabled, .requiresApproval:
            true
        case .disabled, .unavailable:
            false
        }
    }

    var title: String {
        switch self {
        case .disabled:
            "Off"
        case .enabled:
            "On"
        case .requiresApproval:
            "Approval required"
        case .unavailable:
            "Unavailable"
        }
    }
}

enum LaunchAtLoginIssue: Equatable {
    case updateFailed

    var title: String {
        "Unable to update the login item"
    }
}

@MainActor
protocol LaunchAtLoginControlling {
    var state: LaunchAtLoginState { get }

    func setEnabled(_ enabled: Bool) throws
    func openSystemSettings()
}

@MainActor
final class LaunchAtLoginService: LaunchAtLoginControlling {
    private let status: @MainActor () -> SMAppService.Status
    private let register: @MainActor () throws -> Void
    private let unregister: @MainActor () throws -> Void
    private let openLoginItemsSettings: @MainActor () -> Void

    convenience init(service: SMAppService = .mainApp) {
        self.init(
            status: { service.status },
            register: { try service.register() },
            unregister: { try service.unregister() },
            openLoginItemsSettings: { SMAppService.openSystemSettingsLoginItems() }
        )
    }

    init(
        status: @escaping @MainActor () -> SMAppService.Status,
        register: @escaping @MainActor () throws -> Void,
        unregister: @escaping @MainActor () throws -> Void,
        openLoginItemsSettings: @escaping @MainActor () -> Void
    ) {
        self.status = status
        self.register = register
        self.unregister = unregister
        self.openLoginItemsSettings = openLoginItemsSettings
    }

    var state: LaunchAtLoginState {
        switch status() {
        case .notRegistered:
            .disabled
        case .enabled:
            .enabled
        case .requiresApproval:
            .requiresApproval
        case .notFound:
            .unavailable
        @unknown default:
            .unavailable
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            guard !state.isRequested else {
                return
            }
            try register()
        } else {
            guard state.isRequested else {
                return
            }
            try unregister()
        }
    }

    func openSystemSettings() {
        openLoginItemsSettings()
    }
}
