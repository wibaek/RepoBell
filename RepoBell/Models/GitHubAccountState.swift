struct GitHubAccount: Equatable, Sendable {
    let login: String
}

enum GitHubAccountState: Equatable, Sendable {
    case checking
    case authenticated(GitHubAccount)
    case ghUnavailable
    case authenticationRequired
    case unavailable

    var title: String {
        switch self {
        case .checking:
            "Checking GitHub account…"
        case let .authenticated(account):
            "Signed in as @\(account.login)"
        case .ghUnavailable:
            "GitHub CLI not found"
        case .authenticationRequired:
            "GitHub sign-in required"
        case .unavailable:
            "GitHub account unavailable"
        }
    }
}
