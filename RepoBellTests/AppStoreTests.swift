import XCTest
@testable import RepoBell

@MainActor
final class AppStoreTests: XCTestCase {
    func testTogglePollingPausesAndResumes() {
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(.init(login: "wibaek"))
            ),
            pollingService: StubNotificationPoller(result: .success(.empty)),
            systemNotifications: StubSystemNotifications()
        )

        store.togglePolling()
        XCTAssertEqual(store.pollingStatus, .paused)
        XCTAssertEqual(store.pollingActionTitle, "Resume Polling")

        store.togglePolling()
        XCTAssertEqual(store.pollingStatus, .ready)
        XCTAssertEqual(store.pollingActionTitle, "Pause Polling")
    }

    func testRefreshAuthenticationShowsActiveAccount() async {
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(GitHubAccount(login: "wibaek"))
            ),
            systemNotifications: StubSystemNotifications()
        )

        await store.refreshAuthentication()

        XCTAssertEqual(store.accountState, .authenticated(GitHubAccount(login: "wibaek")))
    }

    func testRefreshAuthenticationShowsSignInRequirement() async {
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .failure(GitHubAuthenticationError.authenticationRequired)
            ),
            systemNotifications: StubSystemNotifications()
        )

        await store.refreshAuthentication()

        XCTAssertEqual(store.accountState, .authenticationRequired)
    }

    func testCancelledRefreshPreservesPreviousAccountState() async {
        let authenticator = SequenceGitHubAuthenticator(responses: [
            .success(GitHubAccount(login: "wibaek")),
            .cancelled,
        ])
        let store = AppStore(
            authenticationService: authenticator,
            systemNotifications: StubSystemNotifications()
        )

        await store.refreshAuthentication()
        await store.refreshAuthentication()

        XCTAssertEqual(store.accountState, .authenticated(GitHubAccount(login: "wibaek")))
    }

    func testSuccessfulPollPublishesSnapshotAndServerInterval() async {
        let now = Date(timeIntervalSince1970: 1_000)
        let recent = makeThread(id: "1")
        let poller = StubNotificationPoller(result: .success(NotificationPollingResult(
            changedThreads: [],
            recentThreads: [recent],
            unreadCount: 8,
            nextPollInterval: 75
        )))
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(.init(login: "wibaek"))
            ),
            pollingService: poller,
            systemNotifications: StubSystemNotifications(),
            now: { now }
        )

        let delay = await store.pollNow()

        XCTAssertEqual(delay, 75)
        XCTAssertEqual(store.pollingStatus, .ready)
        XCTAssertNil(store.pollingIssue)
        XCTAssertEqual(store.unreadCount, 8)
        XCTAssertEqual(store.recentNotifications, [recent])
        XCTAssertEqual(store.lastSuccessfulCheckAt, now)
        XCTAssertEqual(store.nextCheckAt, now.addingTimeInterval(75))
    }

    func testRateLimitUsesRetryAfterAndPublishesIssue() async {
        let now = Date(timeIntervalSince1970: 1_000)
        let poller = StubNotificationPoller(
            result: .failure(GitHubNotificationsError.rateLimited(retryAfter: 240))
        )
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(.init(login: "wibaek"))
            ),
            pollingService: poller,
            systemNotifications: StubSystemNotifications(),
            now: { now }
        )

        let delay = await store.pollNow()

        XCTAssertEqual(delay, 240)
        XCTAssertEqual(store.pollingIssue, .rateLimited)
        XCTAssertEqual(store.pollingSummary, "GitHub rate limit reached")
        XCTAssertEqual(store.nextCheckAt, now.addingTimeInterval(240))
    }

    func testTransportFailuresBackOffExponentially() {
        let policy = PollingRetryPolicy(baseDelay: 60, maximumDelay: 900)
        let error = GitHubNotificationsError.transportUnavailable

        XCTAssertEqual(policy.delay(after: error, consecutiveFailureCount: 1), 60)
        XCTAssertEqual(policy.delay(after: error, consecutiveFailureCount: 2), 120)
        XCTAssertEqual(policy.delay(after: error, consecutiveFailureCount: 8), 900)
    }

    func testSuccessfulPollRefreshesAccountAfterAuthenticationFailure() async {
        let poller = SequenceNotificationPoller(responses: [
            .failure(.authenticationRequired),
            .success(.empty),
        ])
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(.init(login: "wibaek"))
            ),
            pollingService: poller,
            systemNotifications: StubSystemNotifications()
        )

        _ = await store.pollNow()
        XCTAssertEqual(store.accountState, .authenticationRequired)

        _ = await store.pollNow()
        XCTAssertEqual(store.accountState, .authenticated(.init(login: "wibaek")))
    }

    func testSuccessfulPollDeliversChangedThreadsToSystemNotifications() async {
        let changedThread = makeThread(id: "42")
        let systemNotifications = StubSystemNotifications()
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(.init(login: "wibaek"))
            ),
            pollingService: StubNotificationPoller(result: .success(NotificationPollingResult(
                changedThreads: [changedThread],
                recentThreads: [changedThread],
                unreadCount: 1,
                nextPollInterval: 60
            ))),
            systemNotifications: systemNotifications
        )

        _ = await store.pollNow()

        XCTAssertEqual(systemNotifications.deliveredThreads, [changedThread])
    }

    func testMarkThreadAsReadUpdatesMenuSnapshotAfterGitHubSucceeds() async {
        let thread = makeThread(id: "42")
        let readService = StubNotificationReadService()
        let store = AppStore(
            pollingService: StubNotificationPoller(result: .success(NotificationPollingResult(
                changedThreads: [],
                recentThreads: [thread],
                unreadCount: 3,
                nextPollInterval: 60
            ))),
            systemNotifications: StubSystemNotifications(),
            readService: readService
        )

        _ = await store.pollNow()
        let didMarkRead = await store.markThreadAsRead(thread)
        let markedThreadIDs = await readService.markedThreadIDs

        XCTAssertTrue(didMarkRead)
        XCTAssertEqual(markedThreadIDs, ["42"])
        XCTAssertEqual(store.unreadCount, 2)
        XCTAssertEqual(store.recentNotifications.first?.unread, false)
    }

    func testMarkThreadAsReadKeepsMenuSnapshotWhenGitHubFails() async {
        let thread = makeThread(id: "42")
        let store = AppStore(
            pollingService: StubNotificationPoller(result: .success(NotificationPollingResult(
                changedThreads: [],
                recentThreads: [thread],
                unreadCount: 3,
                nextPollInterval: 60
            ))),
            systemNotifications: StubSystemNotifications(),
            readService: StubNotificationReadService(shouldFail: true)
        )

        _ = await store.pollNow()
        let didMarkRead = await store.markThreadAsRead(thread)

        XCTAssertFalse(didMarkRead)
        XCTAssertEqual(store.unreadCount, 3)
        XCTAssertEqual(store.recentNotifications.first?.unread, true)
    }

    func testMenuBarStateShowsUnreadBadgeAndValidatesRecentLimit() async {
        let thread = makeThread(id: "42")
        let store = AppStore(
            pollingService: StubNotificationPoller(result: .success(NotificationPollingResult(
                changedThreads: [],
                recentThreads: [thread],
                unreadCount: 1,
                nextPollInterval: 60
            ))),
            systemNotifications: StubSystemNotifications()
        )

        _ = await store.pollNow()

        XCTAssertEqual(store.menuBarSystemImage, "bell.badge.fill")
        XCTAssertEqual(store.menuBarAccessibilityLabel, "RepoBell, 1 unread, Ready")
        XCTAssertEqual(RepoBellPreferences.validatedRecentNotificationLimit(50), 50)
        XCTAssertEqual(RepoBellPreferences.validatedRecentNotificationLimit(7), 10)
    }

    func testLaunchAtLoginUpdatesFromSystemService() {
        let launchAtLogin = StubLaunchAtLoginService(state: .disabled)
        let store = AppStore(
            systemNotifications: StubSystemNotifications(),
            launchAtLoginService: launchAtLogin
        )

        store.setLaunchAtLoginEnabled(true)

        XCTAssertEqual(launchAtLogin.setEnabledValues, [true])
        XCTAssertEqual(store.launchAtLoginState, .enabled)
        XCTAssertNil(store.launchAtLoginIssue)
    }

    func testLaunchAtLoginFailureKeepsActualStateAndShowsIssue() {
        let launchAtLogin = StubLaunchAtLoginService(
            state: .disabled,
            shouldFail: true
        )
        let store = AppStore(
            systemNotifications: StubSystemNotifications(),
            launchAtLoginService: launchAtLogin
        )

        store.setLaunchAtLoginEnabled(true)

        XCTAssertEqual(store.launchAtLoginState, .disabled)
        XCTAssertEqual(store.launchAtLoginIssue, .updateFailed)
    }

    func testRefreshingLaunchAtLoginStateClearsPreviousIssue() {
        let launchAtLogin = StubLaunchAtLoginService(
            state: .disabled,
            shouldFail: true
        )
        let store = AppStore(
            systemNotifications: StubSystemNotifications(),
            launchAtLoginService: launchAtLogin
        )

        store.setLaunchAtLoginEnabled(true)
        store.refreshLaunchAtLoginState()

        XCTAssertNil(store.launchAtLoginIssue)
    }

    private func makeThread(id: String) -> GitHubNotificationThread {
        GitHubNotificationThread(
            id: id,
            repositoryFullName: "wibaek/RepoBell",
            title: "Notification \(id)",
            subjectType: .issue,
            reason: "subscribed",
            unread: true,
            updatedAt: Date(timeIntervalSince1970: 100),
            subjectAPIURL: nil,
            latestCommentAPIURL: nil,
            webURL: URL(string: "https://github.com/wibaek/RepoBell/issues/\(id)")
        )
    }
}

private struct StubGitHubAuthenticator: GitHubAuthenticating {
    let result: Result<GitHubAccount, GitHubAuthenticationError>

    func authenticatedAccount() async throws -> GitHubAccount {
        try result.get()
    }
}

private actor SequenceGitHubAuthenticator: GitHubAuthenticating {
    enum Response: Sendable {
        case success(GitHubAccount)
        case cancelled
    }

    private var responses: [Response]

    init(responses: [Response]) {
        self.responses = responses
    }

    func authenticatedAccount() async throws -> GitHubAccount {
        switch responses.removeFirst() {
        case let .success(account):
            return account
        case .cancelled:
            throw CancellationError()
        }
    }
}

private actor StubNotificationPoller: NotificationPolling {
    let result: Result<NotificationPollingResult, GitHubNotificationsError>

    init(result: Result<NotificationPollingResult, GitHubNotificationsError>) {
        self.result = result
    }

    func poll() async throws -> NotificationPollingResult {
        try result.get()
    }
}

private actor SequenceNotificationPoller: NotificationPolling {
    private var responses: [Result<NotificationPollingResult, GitHubNotificationsError>]

    init(responses: [Result<NotificationPollingResult, GitHubNotificationsError>]) {
        self.responses = responses
    }

    func poll() async throws -> NotificationPollingResult {
        try responses.removeFirst().get()
    }
}

private extension NotificationPollingResult {
    static let empty = NotificationPollingResult(
        changedThreads: [],
        recentThreads: [],
        unreadCount: 0,
        nextPollInterval: 3_600
    )
}

@MainActor
private final class StubSystemNotifications: SystemNotificationDelivering {
    private(set) var deliveredThreads: [GitHubNotificationThread] = []

    func requestPermission() async -> NotificationPermissionState {
        .authorized
    }

    func deliver(_ threads: [GitHubNotificationThread]) async -> Int {
        deliveredThreads.append(contentsOf: threads)
        return threads.count
    }
}

private actor StubNotificationReadService: GitHubNotificationMarkingRead {
    private(set) var markedThreadIDs: [String] = []
    private let shouldFail: Bool

    init(shouldFail: Bool = false) {
        self.shouldFail = shouldFail
    }

    func markThreadAsRead(id: String) async throws {
        if shouldFail {
            throw GitHubNotificationReadError.requestFailed
        }
        markedThreadIDs.append(id)
    }
}

@MainActor
private final class StubLaunchAtLoginService: LaunchAtLoginControlling {
    var state: LaunchAtLoginState
    private(set) var setEnabledValues: [Bool] = []
    private let shouldFail: Bool

    init(state: LaunchAtLoginState, shouldFail: Bool = false) {
        self.state = state
        self.shouldFail = shouldFail
    }

    func setEnabled(_ enabled: Bool) throws {
        setEnabledValues.append(enabled)
        if shouldFail {
            throw LaunchAtLoginTestError.updateFailed
        }
        state = enabled ? .enabled : .disabled
    }

    func openSystemSettings() {}
}

private enum LaunchAtLoginTestError: Error {
    case updateFailed
}
