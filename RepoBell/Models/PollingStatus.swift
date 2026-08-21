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
