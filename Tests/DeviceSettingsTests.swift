import XCTest
@testable import App

/// Ghi lại mọi lệnh gửi đi, trạng thái do test đặt.
private final class RecordingLink: DeviceLink {
    let isSimulated = false
    var connection = LinkConnection.connected
    var latestStatus: DeviceStatus?
    private(set) var sent: [Data] = []
    private let hub = StreamHub<DeviceStatus>()

    init(status: DeviceStatus) { latestStatus = status }

    func start() {}
    func stop() {}
    func connectionUpdates() -> AsyncStream<LinkConnection> { StreamHub<LinkConnection>().stream(current: connection) }
    func statusUpdates() -> AsyncStream<DeviceStatus> { hub.stream(current: latestStatus) }
    func send(_ command: DeviceCommand) async throws { sent.append(command.payload) }
    func readLog() async throws -> EventLog { EventLog(version: ProtocolV1.version, bootId: 1, events: []) }
}

@MainActor
final class DeviceSettingsTests: XCTestCase {
    private func makeMonitor(_ link: any DeviceLink, defaults: UserDefaults = .standard) -> VehicleMonitor {
        VehicleMonitor(link: link, services: MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                                             keepScreenOn: { _ in }, installSounds: {}),
                       deviceDefaults: defaults)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Điều kiện không đạt", file: file, line: line)
    }

    private func started(_ status: DeviceStatus = .sample()) async -> (RecordingLink, VehicleMonitor, DeviceSettings) {
        let link = RecordingLink(status: status)
        let monitor = makeMonitor(link)
        monitor.start()
        await waitUntil { monitor.status != nil }
        return (link, monitor, DeviceSettings(monitor: monitor))
    }

    /// Cho các Task gửi lệnh chạy xong.
    private func settle() async {
        for _ in 0..<200 { await Task.yield() }
    }

    // MARK: - Tắt cảm biến phải xác nhận

    func testTurningRadarOffAsksFirstAndSaysItComesBackAfterRestart() async {
        let (link, _, settings) = await started()
        settings.setSensor(.radar, on: false)
        await settle()
        XCTAssertTrue(link.sent.isEmpty, "Chưa xác nhận thì chưa gửi lệnh tắt")
        XCTAssertEqual(settings.pendingOff, .radar)
        XCTAssertTrue(settings.confirmationTitle.contains("radar"))
        XCTAssertTrue(settings.confirmationMessage.contains("tự bật lại"))

        settings.confirmOff()
        await waitUntil { !link.sent.isEmpty }
        XCTAssertEqual(link.sent, [Data([4, 0])])
        XCTAssertNil(settings.pendingOff)
    }

    func testCancelTurningGasOffSendsNothing() async {
        let (link, _, settings) = await started()
        settings.setSensor(.gas, on: false)
        XCTAssertTrue(settings.confirmationMessage.contains("cảm biến khí"))
        settings.cancelOff()
        settings.confirmOff()
        await settle()
        XCTAssertTrue(link.sent.isEmpty)
        XCTAssertNil(settings.pendingOff)
    }

    func testTurningSensorBackOnSendsRightAway() async {
        var off = DeviceStatus.sample()
        off.gasOn = false
        let (link, _, settings) = await started(off)
        settings.setSensor(.gas, on: true)
        await waitUntil { !link.sent.isEmpty }
        XCTAssertEqual(link.sent, [Data([3, 1])])
    }

    // MARK: - Nơi lắp và tự đỗ xe

    func testChoosingHomeSendsCommandSix() async {
        let (link, _, settings) = await started(.sample(placeHome: false))
        settings.setPlace(home: true)
        await waitUntil { !link.sent.isEmpty }
        XCTAssertEqual(link.sent, [Data([6, 1])])
    }

    func testChoosingCarFromHomeSendsCommandSixZero() async {
        let (link, _, settings) = await started(.sample(placeHome: true))
        settings.setPlace(home: false)
        await waitUntil { !link.sent.isEmpty }
        XCTAssertEqual(link.sent, [Data([6, 0])])
    }

    func testChoosingCurrentPlaceSendsNothing() async {
        let (link, _, settings) = await started(.sample(placeHome: true))
        settings.setPlace(home: true)
        settings.setAutoPark(true)
        await settle()
        XCTAssertTrue(link.sent.isEmpty)
    }

    func testAutoParkOffSendsCommandSeven() async {
        let (link, _, settings) = await started()
        settings.setAutoPark(false)
        await waitUntil { !link.sent.isEmpty }
        XCTAssertEqual(link.sent, [Data([7, 0])])
    }

    // MARK: - Quên thiết bị

    func testForgetDeviceRemovesRememberedUUID() async throws {
        let suite = "DeviceSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(UUID().uuidString, forKey: "bluetooth.deviceID")

        let link = RecordingLink(status: .sample())
        let monitor = makeMonitor(link, defaults: defaults)
        monitor.start()
        await waitUntil { monitor.status != nil }

        DeviceSettings(monitor: monitor).forgetDevice()
        XCTAssertNil(defaults.string(forKey: "bluetooth.deviceID"))
        XCTAssertNil(monitor.status)
        guard case .disconnected(let message) = monitor.connection else {
            return XCTFail("Quên thiết bị thì phải ở trạng thái chưa nối")
        }
        XCTAssertTrue(message.contains("Nối thiết bị"))
        XCTAssertTrue(monitor.canRetryConnection)
    }

    func testConnectAfterForgetStartsFreshLink() async {
        var made = 0
        let fresh = RecordingLink(status: .sample())
        let monitor = VehicleMonitor(link: RecordingLink(status: .sample()),
                                     services: MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                                               keepScreenOn: { _ in }, installSounds: {}),
                                     realLink: { made += 1; return fresh })
        monitor.start()
        await waitUntil { monitor.status != nil }
        monitor.forgetDevice()
        monitor.connectDevice()
        XCTAssertEqual(made, 1, "Đã ngắt hẳn thì Nối thiết bị phải dò lại bằng bản Bluetooth mới")
        await waitUntil { monitor.status != nil && monitor.connection == .connected }
    }

    // MARK: - Màn Giám sát khi cảm biến tắt (-mockDevice)

    private func summary(_ monitor: VehicleMonitor) -> MonitorSummary {
        MonitorSummary(status: monitor.status, connection: monitor.connection, isSimulated: monitor.isSimulated,
                       lastUpdate: monitor.lastUpdate)
    }

    func testRadarOffInSimulationShowsNoticeOnMonitor() async {
        let link = SimulatedLink(sleeper: nil)
        let monitor = makeMonitor(link)
        monitor.start()
        await waitUntil { monitor.status != nil }
        XCTAssertNil(summary(monitor).sensorOffNotice)

        let settings = DeviceSettings(monitor: monitor)
        settings.setSensor(.radar, on: false)
        settings.confirmOff()
        await waitUntil { link.latestStatus?.radarOn == false }
        link.advance(seconds: 1)
        await waitUntil { monitor.status?.radarOn == false }

        let notice = summary(monitor).sensorOffNotice
        XCTAssertTrue(notice?.contains("Radar đang tắt") == true, notice ?? "không có cảnh báo")
        XCTAssertTrue(notice?.contains("bật lại") == true)
    }

    func testSensorOffNoticeStaysWhileCalibratingOrAlarming() {
        var s = DeviceStatus.sample(alarm: .gasDanger)
        s.radarOn = false
        s.gasOn = false
        s.calibrating = true
        let summary = MonitorSummary(status: s, connection: .connected, isSimulated: true, lastUpdate: .now)
        XCTAssertEqual(summary.sensorOffNotice?.hasPrefix("Cảm biến khí và radar đang tắt"), true)
    }

    func testNoticeHiddenWhenNotConnected() {
        var s = DeviceStatus.sample()
        s.radarOn = false
        let summary = MonitorSummary(status: s, connection: .signalLost, isSimulated: true, lastUpdate: .now)
        XCTAssertNil(summary.sensorOffNotice, "Số cũ không dùng để báo cảm biến đang tắt")
    }
}
