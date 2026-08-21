import XCTest
@testable import RepoBell

@MainActor
final class AppStoreTests: XCTestCase {
    func testTogglePollingPausesAndResumes() {
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .success(.init(login: "wibaek"))
            )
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
            )
        )

        await store.refreshAuthentication()

        XCTAssertEqual(store.accountState, .authenticated(GitHubAccount(login: "wibaek")))
    }

    func testRefreshAuthenticationShowsSignInRequirement() async {
        let store = AppStore(
            authenticationService: StubGitHubAuthenticator(
                result: .failure(GitHubAuthenticationError.authenticationRequired)
            )
        )

        await store.refreshAuthentication()

        XCTAssertEqual(store.accountState, .authenticationRequired)
    }

    func testCancelledRefreshPreservesPreviousAccountState() async {
        let authenticator = SequenceGitHubAuthenticator(responses: [
            .success(GitHubAccount(login: "wibaek")),
            .cancelled,
        ])
        let store = AppStore(authenticationService: authenticator)

        await store.refreshAuthentication()
        await store.refreshAuthentication()

        XCTAssertEqual(store.accountState, .authenticated(GitHubAccount(login: "wibaek")))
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
