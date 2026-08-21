import ServiceManagement
import XCTest
@testable import RepoBell

@MainActor
final class LaunchAtLoginServiceTests: XCTestCase {
    func testRegistersMainAppAndReportsApprovalRequirement() throws {
        let stub = StubAppService(status: .notRegistered)
        let service = makeService(stub)

        try service.setEnabled(true)

        XCTAssertEqual(stub.registerCallCount, 1)
        XCTAssertEqual(service.state, .requiresApproval)
        XCTAssertTrue(service.state.isRequested)
    }

    func testDoesNotRegisterAgainWhenAlreadyRequested() throws {
        let stub = StubAppService(status: .requiresApproval)
        let service = makeService(stub)

        try service.setEnabled(true)

        XCTAssertEqual(stub.registerCallCount, 0)
    }

    func testUnregistersEnabledMainApp() throws {
        let stub = StubAppService(status: .enabled)
        let service = makeService(stub)

        try service.setEnabled(false)

        XCTAssertEqual(stub.unregisterCallCount, 1)
        XCTAssertEqual(service.state, .disabled)
    }

    func testMapsMissingServiceAndOpensSystemSettings() {
        let stub = StubAppService(status: .notFound)
        let service = makeService(stub)

        XCTAssertEqual(service.state, .unavailable)
        service.openSystemSettings()
        XCTAssertEqual(stub.openSettingsCallCount, 1)
    }

    private func makeService(_ stub: StubAppService) -> LaunchAtLoginService {
        LaunchAtLoginService(
            status: { stub.status },
            register: { try stub.register() },
            unregister: { try stub.unregister() },
            openLoginItemsSettings: { stub.openSettingsCallCount += 1 }
        )
    }
}

@MainActor
private final class StubAppService {
    var status: SMAppService.Status
    var registerCallCount = 0
    var unregisterCallCount = 0
    var openSettingsCallCount = 0

    init(status: SMAppService.Status) {
        self.status = status
    }

    func register() throws {
        registerCallCount += 1
        status = .requiresApproval
    }

    func unregister() throws {
        unregisterCallCount += 1
        status = .notRegistered
    }
}
