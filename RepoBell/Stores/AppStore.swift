import Observation

@MainActor
@Observable
final class AppStore {
    private(set) var pollingStatus: PollingStatus = .ready
    private(set) var unreadCount = 0

    var pollingActionTitle: String {
        pollingStatus == .paused ? "Resume Polling" : "Pause Polling"
    }

    func togglePolling() {
        pollingStatus = pollingStatus == .paused ? .ready : .paused
    }
}
