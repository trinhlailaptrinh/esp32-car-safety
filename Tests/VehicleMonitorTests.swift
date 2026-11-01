import XCTest
@testable import App

/// Máy không có Bluetooth: chỉ cần biết link có khởi động lại không.
@MainActor
private final class StubCentral: BLECentral {
    var onEvent: ((BLEEvent) -> Void)?
    let state = BLEAdapterState.unsupported
    var activations = 0

    func activate() { activations += 1 }
    func scan() {}
    func stopScan() {}
    func retrievePeripheral(_: UUID) -> (any BLEPeripheral)? { nil }
    func connect(_: any BLEPeripheral) {}
    func cancel(_: any BLEPeripheral) {}
}

@MainActor
final class VehicleMonitorTests: XCTestCase {
    private var notifications: FakeNotifications!
    private var sound: FakeSound!

    override func setUp() async throws {
        notifications = FakeNotifications()
        sound = FakeSound()
    }

    private func makeMonitor(_ link: any DeviceLink) -> VehicleMonitor {
        VehicleMonitor(link: link, services: MonitorServices(notifications: notifications, sound: sound,
                                                             keepScreenOn: { _ in }, installSounds: {}))
    }

    /// Luồng giao qua Task nên cần nhường lượt tới khi điều kiện đạt; không chờ theo thời gian thật cố định.
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("điều kiện không đạt", file: file, line: line)
    }

    func testReconnectInSimulationLeavesTheDisconnectedScenario() async {
        let link = SimulatedLink(scenario: .disconnected, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        await waitUntil { monitor.status != nil }
        link.advance(seconds: 120)
        await waitUntil { if case .disconnected = monitor.connection { true } else { false } }

        monitor.reconnect()

        await waitUntil { monitor.connection == .connected && monitor.status != nil }
        XCTAssertEqual(monitor.scenario, .normal)
    }

    func testMonitorFollowsLinkStatusAndConnection() async {
        let link = SimulatedLink(scenario: .disconnected, sleeper: nil)
        let monitor = makeMonitor(link)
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
        let monitor = makeMonitor(link)
        monitor.start()
        monitor.send(.setParked(true))
        await waitUntil { monitor.status?.parked == true }
        monitor.stop()
    }

    func testFailedCommandShowsPlainError() async {
        let monitor = makeMonitor(NoDeviceLink())
        monitor.send(.acknowledge)
        await waitUntil { monitor.errorMessage != nil }
        XCTAssertEqual(monitor.errorMessage, "Không gửi được lệnh tới xe.")
        XCTAssertFalse(monitor.busy)
    }

    func testUseSimulationSwitchesFromNoDevice() async {
        let monitor = makeMonitor(NoDeviceLink())
        monitor.start()
        XCTAssertFalse(monitor.isSimulated)
        monitor.useSimulation()
        XCTAssertTrue(monitor.isSimulated)
        await waitUntil { monitor.status != nil && monitor.connection == .connected }
        monitor.stop()
    }

    func testRunScenarioRestartsSimulation() async {
        let link = SimulatedLink(scenario: .normal, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        link.advance(seconds: 5)
        await waitUntil { monitor.status?.uptimeSec == 5 }
        monitor.runScenario(.sensorFault)
        XCTAssertEqual(monitor.scenario, .sensorFault)
        await waitUntil { monitor.status?.gasFault == true }
        monitor.stop()
    }

    // MARK: - Thử Nghiệm Viên TC3: khí nguy hiểm phải hiện màn báo động có nút tắt tiếng

    func testGasDangerShowsAlarmScreenUntilSilenced() async {
        let link = SimulatedLink(scenario: .normal, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        await waitUntil { monitor.status != nil }
        XCTAssertFalse(monitor.showsAlarmScreen)

        monitor.runScenario(.gasDanger)
        link.advance(seconds: 3)
        await waitUntil { monitor.status?.alarm == .gasDanger }
        XCTAssertTrue(monitor.showsAlarmScreen)

        monitor.acknowledge()
        await waitUntil { monitor.status?.silenced == true }
        XCTAssertFalse(monitor.showsAlarmScreen, "đã tắt tiếng thì trả lại màn chính")
        monitor.stop()
    }

    // MARK: - Bluetooth thật

    func testRetryRestartsRealLinkAfterItGaveUp() async {
        let central = StubCentral()
        let link = BluetoothLink(central: central, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.retryConnection()
        XCTAssertEqual(central.activations, 0, "chưa bắt đầu thì chưa có gì để thử lại")

        monitor.start()
        await waitUntil {
            if case .disconnected(let message) = monitor.connection { return message.contains("Mô phỏng") }
            return false
        }
        XCTAssertTrue(monitor.canRetryConnection)
        XCTAssertEqual(central.activations, 1)

        monitor.retryConnection()
        XCTAssertEqual(central.activations, 2)
        monitor.stop()
    }

    func testSimulationNeverOffersRetry() async {
        let link = SimulatedLink(scenario: .disconnected, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        link.advance(seconds: 6)
        await waitUntil { monitor.connection != .connected }
        XCTAssertFalse(monitor.canRetryConnection)
        monitor.stop()
    }

    func testAcknowledgeButtonUsesSpecWording() {
        XCTAssertEqual(AlarmType.gasWarn.acknowledgeTitle, "Tắt tiếng 5 phút")
        XCTAssertEqual(AlarmType.gasDanger.acknowledgeTitle, "Tắt tiếng 5 phút")
        XCTAssertEqual(AlarmType.person.acknowledgeTitle, "Đã kiểm tra xe")
        XCTAssertEqual(AlarmType.critical.acknowledgeTitle, "Đã kiểm tra xe")
    }

    /// Hộp hỏi quyền của hệ thống che app: `-mockDevice` phải vào thẳng được, không ai bấm hộ.
    func testSimulationAtLaunchDoesNotAskNotificationPermission() {
        let monitor = makeMonitor(SimulatedLink(scenario: .normal, sleeper: nil))
        monitor.start()
        XCTAssertEqual(notifications.permissionRequests, 0)
        monitor.stop()
    }

    func testRealLinkStillAsksNotificationPermissionOnce() {
        let monitor = makeMonitor(NoDeviceLink())
        monitor.start()
        monitor.start()
        XCTAssertEqual(notifications.permissionRequests, 1)
        monitor.stop()
    }

    // MARK: - Nối báo động và nhắc rời xe

    func testConnectionLossFromLinkSchedulesReminder() async {
        let link = SimulatedLink(scenario: .disconnected, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        link.advance(seconds: 6)
        await waitUntil { !notifications.scheduled.isEmpty }
        XCTAssertEqual(notifications.scheduled.map(\.id), [AlertNotification.leftVehicleId])
        monitor.stop()
    }

    func testStoppingByHandDoesNotSchedule() async {
        let link = SimulatedLink(scenario: .normal, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        await waitUntil { monitor.connection == .connected && monitor.status != nil }
        monitor.stop()
        for _ in 0..<100 { await Task.yield() }
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testAlarmReachesSoundAndNotification() async {
        let link = SimulatedLink(scenario: .gasDanger, sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        link.advance(seconds: 3)
        await waitUntil { monitor.status?.alarm == .gasDanger }
        XCTAssertEqual(sound.played.last, .gasDanger)
        XCTAssertEqual(notifications.scheduled.last, .alarm(.gasDanger))
        monitor.stop()
    }

    func testVoiceSettingReachesPlayer() {
        let saved = UserDefaults.standard.object(forKey: "voice")
        defer { UserDefaults.standard.set(saved, forKey: "voice") }
        let monitor = makeMonitor(NoDeviceLink())
        monitor.voiceEnabled = false
        XCTAssertFalse(sound.voiceEnabled)
        monitor.voiceEnabled = true
        XCTAssertTrue(sound.voiceEnabled)
    }
}
