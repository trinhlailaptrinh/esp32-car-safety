import XCTest
@testable import App

@MainActor
final class CarMonitorTests: XCTestCase {
    /// Luồng giao qua Task nên cần nhường lượt tới khi điều kiện đạt; không chờ theo thời gian thật cố định.
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("điều kiện không đạt", file: file, line: line)
    }

    func testMonitorFollowsLinkStatusAndConnection() async {
        let link = SimulatedLink(scenario: .disconnected, sleeper: nil)
        let monitor = CarMonitor(link: link)
        XCTAssertTrue(monitor.isSimulated)
        XCTAssertEqual(monitor.scenario, .disconnected)

        monitor.start()
        link.advance(seconds: 3)
        await waitUntil { monitor.status?.uptimeSec == 3 }
        XCTAssertEqual(monitor.connection, .connected)

        link.advance(seconds: 3)
        // Giữ khung cuối (giây 4) để biết tình trạng trước khi mất kết nối
        await waitUntil { monitor.connection != .connected && monitor.status?.uptimeSec == 4 }
        monitor.stop()
    }

    func testCommandReachesLink() async {
        let link = SimulatedLink(scenario: .normal, sleeper: nil)
        let monitor = CarMonitor(link: link)
        monitor.start()
        monitor.send(.setParked(true))
        await waitUntil { monitor.status?.parked == true }
        monitor.stop()
    }

    func testFailedCommandShowsPlainError() async {
        let monitor = CarMonitor(link: NoDeviceLink())
        monitor.send(.acknowledge)
        await waitUntil { monitor.errorMessage != nil }
        XCTAssertEqual(monitor.errorMessage, "Không gửi được lệnh tới xe.")
        XCTAssertFalse(monitor.busy)
    }

    func testUseSimulationSwitchesFromNoDevice() async {
        let monitor = CarMonitor(link: NoDeviceLink())
        monitor.start()
        XCTAssertFalse(monitor.isSimulated)
        monitor.useSimulation()
        XCTAssertTrue(monitor.isSimulated)
        await waitUntil { monitor.status != nil && monitor.connection == .connected }
        monitor.stop()
    }

    func testRunScenarioRestartsSimulation() async {
        let link = SimulatedLink(scenario: .normal, sleeper: nil)
        let monitor = CarMonitor(link: link)
        monitor.start()
        link.advance(seconds: 5)
        await waitUntil { monitor.status?.uptimeSec == 5 }
        monitor.runScenario(.sensorFault)
        XCTAssertEqual(monitor.scenario, .sensorFault)
        await waitUntil { monitor.status?.gasFault == true }
        monitor.stop()
    }
}
