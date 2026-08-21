import Foundation
import Observation

protocol PollingSleeping: Sendable {
    func sleep(for duration: TimeInterval) async throws
}

struct TaskPollingSleeper: PollingSleeping {
    func sleep(for duration: TimeInterval) async throws {
        try await Task.sleep(for: .seconds(max(0, duration)))
    }
}

@MainActor
@Observable
final class AppStore {
    private(set) var pollingStatus: PollingStatus = .ready
    private(set) var pollingIssue: PollingIssue?
    private(set) var unreadCount = 0
    private(set) var recentNotifications: [GitHubNotificationThread] = []
    private(set) var accountState: GitHubAccountState = .checking
    private(set) var notificationPermission: NotificationPermissionState = .unknown
    private(set) var launchAtLoginState: LaunchAtLoginState = .disabled
    private(set) var launchAtLoginIssue: LaunchAtLoginIssue?
    private(set) var lastSuccessfulCheckAt: Date?
    private(set) var nextCheckAt: Date?

    private let authenticationService: any GitHubAuthenticating
    private let pollingService: any NotificationPolling
    private let systemNotifications: any SystemNotificationDelivering
    private let readService: any GitHubNotificationMarkingRead
    private let launchAtLoginService: any LaunchAtLoginControlling
    private let sleeper: any PollingSleeping
    private let retryPolicy: PollingRetryPolicy
    private let now: @Sendable () -> Date
    private var pollingTask: Task<Void, Never>?
    private var consecutiveFailureCount = 0

    init(
        authenticationService: any GitHubAuthenticating = GitHubAuthenticationService(),
        pollingService: any NotificationPolling = NotificationPollingService(),
        systemNotifications: any SystemNotificationDelivering = SystemNotificationService(),
        readService: any GitHubNotificationMarkingRead = GitHubNotificationReadService(),
        launchAtLoginService: any LaunchAtLoginControlling = LaunchAtLoginService(),
        sleeper: any PollingSleeping = TaskPollingSleeper(),
        retryPolicy: PollingRetryPolicy = PollingRetryPolicy(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.authenticationService = authenticationService
        self.pollingService = pollingService
        self.systemNotifications = systemNotifications
        self.readService = readService
        self.launchAtLoginService = launchAtLoginService
        self.sleeper = sleeper
        self.retryPolicy = retryPolicy
        self.now = now
    }

    var pollingActionTitle: String {
        pollingStatus == .paused ? "Resume Polling" : "Pause Polling"
    }

    var pollingSummary: String {
        pollingIssue?.title ?? pollingStatus.title
    }

    var menuBarSystemImage: String {
        if pollingIssue != nil {
            return "exclamationmark.triangle"
        }
        if pollingStatus == .ready, unreadCount > 0 {
            return "bell.badge.fill"
        }
        return pollingStatus.systemImage
    }

    var menuBarAccessibilityLabel: String {
        "RepoBell, \(unreadCount) unread, \(pollingSummary)"
    }

    func start() async {
        refreshLaunchAtLoginState()
        notificationPermission = await systemNotifications.requestPermission()
        await refreshAuthentication()
        startPolling()
    }

    func refreshLaunchAtLoginState(clearingIssue: Bool = true) {
        launchAtLoginState = launchAtLoginService.state
        if clearingIssue {
            launchAtLoginIssue = nil
        }
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        launchAtLoginIssue = nil
        do {
            try launchAtLoginService.setEnabled(enabled)
        } catch {
            launchAtLoginIssue = .updateFailed
            refreshLaunchAtLoginState(clearingIssue: false)
            return
        }
        refreshLaunchAtLoginState()
    }

    func openLoginItemsSettings() {
        launchAtLoginService.openSystemSettings()
    }

    func togglePolling() {
        if pollingStatus == .paused {
            pollingStatus = .ready
            startPolling()
        } else {
            pollingTask?.cancel()
            pollingTask = nil
            pollingStatus = .paused
            nextCheckAt = nil
        }
    }

    func refreshAuthentication() async {
        let previousAccountState = accountState
        accountState = .checking

        do {
            let account = try await authenticationService.authenticatedAccount()
            accountState = .authenticated(account)
        } catch is CancellationError {
            accountState = previousAccountState
        } catch let error as GitHubAuthenticationError {
            switch error {
            case .cliUnavailable:
                accountState = .ghUnavailable
            case .authenticationRequired:
                accountState = .authenticationRequired
            case .requestFailed, .invalidResponse:
                accountState = .unavailable
            }
        } catch {
            accountState = .unavailable
        }
    }

    @discardableResult
    func markThreadAsRead(_ thread: GitHubNotificationThread) async -> Bool {
        guard thread.unread else {
            return true
        }

        do {
            try await readService.markThreadAsRead(id: thread.id)
        } catch {
            return false
        }

        guard let index = recentNotifications.firstIndex(where: { $0.id == thread.id }),
              recentNotifications[index].unread
        else {
            return true
        }

        recentNotifications[index].unread = false
        unreadCount = max(0, unreadCount - 1)
        return true
    }

    @discardableResult
    func pollNow() async -> TimeInterval {
        guard pollingStatus != .paused else {
            return 0
        }

        pollingStatus = .polling
        nextCheckAt = nil

        do {
            let result = try await pollingService.poll()
            try Task.checkCancellation()

            unreadCount = result.unreadCount
            recentNotifications = result.recentThreads
            _ = await systemNotifications.deliver(result.changedThreads)
            pollingIssue = nil
            pollingStatus = .ready
            consecutiveFailureCount = 0
            let checkDate = now()
            lastSuccessfulCheckAt = checkDate
            nextCheckAt = checkDate.addingTimeInterval(result.nextPollInterval)
            if shouldRefreshAccountAfterSuccessfulPoll {
                await refreshAuthentication()
            }
            return result.nextPollInterval
        } catch is CancellationError {
            return 0
        } catch {
            consecutiveFailureCount += 1
            pollingIssue = PollingIssue(error: error)
            updateAccountState(for: error)
            pollingStatus = .ready

            let delay = retryPolicy.delay(
                after: error,
                consecutiveFailureCount: consecutiveFailureCount
            )
            nextCheckAt = now().addingTimeInterval(delay)
            return delay
        }
    }

    private func startPolling() {
        guard pollingTask == nil, pollingStatus != .paused else {
            return
        }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = await self?.pollNow(),
                      let sleeper = self?.sleeper
                else {
                    return
                }
                guard !Task.isCancelled, delay > 0 else {
                    return
                }

                do {
                    try await sleeper.sleep(for: delay)
                } catch {
                    return
                }
            }
        }
    }

    private func updateAccountState(for error: Error) {
        guard let error = error as? GitHubNotificationsError else {
            return
        }

        switch error {
        case .cliUnavailable:
            accountState = .ghUnavailable
        case .authenticationRequired:
            accountState = .authenticationRequired
        default:
            break
        }
    }

    private var shouldRefreshAccountAfterSuccessfulPoll: Bool {
        if case .authenticated = accountState {
            return false
        }
        return true
    }
}
