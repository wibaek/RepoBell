import Foundation

enum PollingStatus: Equatable {
    case ready
    case polling
    case paused

    var title: String {
        switch self {
        case .ready:
            "Ready"
        case .polling:
            "Checking GitHub"
        case .paused:
            "Polling paused"
        }
    }

    var systemImage: String {
        switch self {
        case .ready:
            "bell"
        case .polling:
            "arrow.triangle.2.circlepath"
        case .paused:
            "bell.slash"
        }
    }
}

enum PollingIssue: Equatable {
    case ghUnavailable
    case authenticationRequired
    case permissionDenied
    case rateLimited
    case networkUnavailable
    case serviceUnavailable
    case stateUnavailable
    case unknown

    init(error: Error) {
        guard let error = error as? GitHubNotificationsError else {
            self = .stateUnavailable
            return
        }

        switch error {
        case .cliUnavailable:
            self = .ghUnavailable
        case .authenticationRequired:
            self = .authenticationRequired
        case .permissionDenied:
            self = .permissionDenied
        case .rateLimited:
            self = .rateLimited
        case .transportUnavailable:
            self = .networkUnavailable
        case .serverUnavailable:
            self = .serviceUnavailable
        case .requestFailed, .invalidResponse:
            self = .unknown
        }
    }

    var title: String {
        switch self {
        case .ghUnavailable:
            "gh CLI not found"
        case .authenticationRequired:
            "Sign in with gh"
        case .permissionDenied:
            "Notification access required"
        case .rateLimited:
            "GitHub rate limit reached"
        case .networkUnavailable:
            "Network unavailable"
        case .serviceUnavailable:
            "GitHub temporarily unavailable"
        case .stateUnavailable:
            "Local state unavailable"
        case .unknown:
            "Unable to check notifications"
        }
    }
}

struct PollingRetryPolicy: Sendable {
    private let baseDelay: TimeInterval
    private let maximumDelay: TimeInterval
    private let configurationDelay: TimeInterval

    init(
        baseDelay: TimeInterval = 60,
        maximumDelay: TimeInterval = 15 * 60,
        configurationDelay: TimeInterval = 5 * 60
    ) {
        self.baseDelay = baseDelay
        self.maximumDelay = maximumDelay
        self.configurationDelay = configurationDelay
    }

    func delay(after error: Error, consecutiveFailureCount: Int) -> TimeInterval {
        if let notificationError = error as? GitHubNotificationsError {
            switch notificationError {
            case let .rateLimited(retryAfter):
                return max(1, retryAfter ?? baseDelay)
            case .cliUnavailable, .authenticationRequired, .permissionDenied:
                return configurationDelay
            case .transportUnavailable, .serverUnavailable, .requestFailed, .invalidResponse:
                break
            }
        } else {
            return configurationDelay
        }

        let exponent = max(0, min(consecutiveFailureCount - 1, 10))
        return min(maximumDelay, baseDelay * pow(2, Double(exponent)))
    }
}
