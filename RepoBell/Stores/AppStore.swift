import Observation

@MainActor
@Observable
final class AppStore {
    private(set) var pollingStatus: PollingStatus = .ready
    private(set) var unreadCount = 0
    private(set) var accountState: GitHubAccountState = .checking

    private let authenticationService: any GitHubAuthenticating

    init(authenticationService: any GitHubAuthenticating = GitHubAuthenticationService()) {
        self.authenticationService = authenticationService
    }

    var pollingActionTitle: String {
        pollingStatus == .paused ? "Resume Polling" : "Pause Polling"
    }

    func togglePolling() {
        pollingStatus = pollingStatus == .paused ? .ready : .paused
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
}
