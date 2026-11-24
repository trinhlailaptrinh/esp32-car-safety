import XCTest
@testable import App

@MainActor
final class FakePermissions: OnboardingPermissions {
    var bluetoothAnswer = PermissionState.granted
    var notificationAnswer = PermissionState.granted
    var bluetooth = PermissionState.notAsked
    var notifications = PermissionState.notAsked
    private(set) var requests: [String] = []
    private(set) var settingsOpened = 0

    func bluetoothState() -> PermissionState { bluetooth }
    func notificationState() async -> PermissionState { notifications }

    func requestBluetooth() async -> PermissionState {
        requests.append("bluetooth")
        bluetooth = bluetoothAnswer
        return bluetooth
    }

    func requestNotifications() async -> PermissionState {
        requests.append("notifications")
        notifications = notificationAnswer
        return notifications
    }

    func openSettings() { settingsOpened += 1 }
}

/// Bản Bluetooth giả: `start()` vào dò như BluetoothLink, test tự đặt trạng thái nối.
private final class ScriptedLink: DeviceLink {
    let isSimulated = false
    private(set) var connection = LinkConnection.disconnected("Chưa nối thiết bị nào.")
    var latestStatus: DeviceStatus?
    var sendFails = false
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var sent: [Data] = []
    private let connections = StreamHub<LinkConnection>()
    private let statuses = StreamHub<DeviceStatus>()

    func start() {
        starts += 1
        set(.connecting)
    }

    func stop() {
        stops += 1
        set(.disconnected("Đã ngắt kết nối với xe."))
    }

    func set(_ new: LinkConnection) {
        connection = new
        connections.yield(new)
    }

    func deliver(_ status: DeviceStatus) {
        latestStatus = status
        statuses.yield(status)
    }

    func connectionUpdates() -> AsyncStream<LinkConnection> { connections.stream(current: connection) }
    func statusUpdates() -> AsyncStream<DeviceStatus> { statuses.stream(current: latestStatus) }

    func send(_ command: DeviceCommand) async throws {
        if sendFails { throw DeviceLinkError.commandFailed }
        sent.append(command.payload)
    }

    func readLog() async throws -> EventLog { EventLog(version: ProtocolV1.version, bootId: 1, events: []) }
}

@MainActor
final class OnboardingFlowTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var link: ScriptedLink!
    private var monitor: VehicleMonitor!
    private var permissions: FakePermissions!
    private var contacts: EmergencyContacts!

    override func setUp() async throws {
        suite = "onboarding.tests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        link = ScriptedLink()
        monitor = makeMonitor(link)
        permissions = FakePermissions()
        contacts = EmergencyContacts(defaults: defaults)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeMonitor(_ link: any DeviceLink) -> VehicleMonitor {
        VehicleMonitor(link: link, services: MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                                             keepScreenOn: { _ in }, installSounds: {}),
                       realLink: { [unowned self] in self.link }, deviceDefaults: defaults)
    }

    private func makeFlow(skip: Bool = false) -> OnboardingFlow {
        OnboardingFlow(monitor: monitor, contacts: contacts, permissions: permissions, defaults: defaults, skip: skip)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        // Rộng tay: cả bộ chạy cùng UI test trên máy bận, 3 giây từng hụt dù luồng vẫn tới
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition(), "chờ quá lâu", file: file, line: line)
    }

    /// Đi tới bước nối với mọi quyền đã cho.
    private func flowAtDeviceStep() async -> OnboardingFlow {
        let flow = makeFlow()
        await flow.perform(.proceed)
        await flow.perform(.askPermissions)
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .device)
        return flow
    }

    private func connect(_ flow: OnboardingFlow) async {
        await flow.perform(.search("Nối thiết bị"))
        await deviceAnswers()
    }

    private func deviceAnswers() async {
        link.deliver(.sample())
        link.set(.connected)
        await waitUntil { self.monitor.connection == .connected && self.monitor.status != nil }
    }

    private func finishWithSimulation(_ flow: OnboardingFlow) async {
        await flow.perform(.useSimulation)
        await flow.perform(.finish("Bỏ qua"))
    }

    // MARK: - Tiêu chí 1: thứ tự bước

    func testStepsGoInOrderFromIntroToFinish() async {
        var seen = [OnboardingStep]()
        let flow = makeFlow()
        XCTAssertFalse(flow.isFinished)
        seen.append(flow.step)
        await flow.perform(.proceed)
        seen.append(flow.step)
        await flow.perform(.askPermissions)
        await flow.perform(.proceed)
        seen.append(flow.step)
        await connect(flow)
        await flow.perform(.proceed)
        seen.append(flow.step)
        await flow.perform(.proceed)
        seen.append(flow.step)
        XCTAssertEqual(seen, [.intro, .permissions, .device, .place, .contacts])
        XCTAssertEqual(flow.secondaryAction, .finish("Bỏ qua"), "Người thân bỏ qua được")
        await flow.perform(.finish("Bỏ qua"))
        XCTAssertTrue(flow.isFinished)
    }

    func testPermissionsAreAskedOnlyAfterTheReasonIsShown() async {
        await makeFlow().appeared()
        XCTAssertTrue(permissions.requests.isEmpty, "Vào app chưa được hỏi quyền")
        XCTAssertEqual(link.starts, 0, "Bật link sẽ làm iOS hỏi Bluetooth trước màn giải thích")
        let flow = makeFlow()
        await flow.perform(.proceed)
        XCTAssertEqual(flow.primaryAction, .askPermissions)
        await flow.perform(.askPermissions)
        XCTAssertEqual(permissions.requests, ["bluetooth", "notifications"])
        XCTAssertEqual(flow.primaryAction, .proceed)
    }

    func testCannotLeaveDeviceStepWithoutDeviceOrSimulation() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .device)
    }

    func testBackReturnsToPreviousStepWithoutDroppingTheDevice() async {
        let flow = await flowAtDeviceStep()
        await connect(flow)
        let stopsBefore = link.stops
        await flow.perform(.proceed)
        flow.back()
        XCTAssertEqual(flow.step, .device)
        XCTAssertEqual(flow.devicePhase, .connected)
        XCTAssertEqual(link.stops, stopsBefore)
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .place)
    }

    func testIntroStatesBluetoothRangeLimit() {
        XCTAssertEqual(makeFlow().screen.note?.contains("Ngoài tầm Bluetooth"), true)
    }

    func testBackIsNotOfferedOnFirstStep() {
        XCTAssertFalse(makeFlow().canGoBack)
    }

    // MARK: - Tiêu chí 1: từ chối quyền vẫn đi tiếp bằng mô phỏng

    func testBluetoothDeniedContinuesWithSimulation() async {
        permissions.bluetoothAnswer = .denied
        let flow = makeFlow()
        await flow.perform(.proceed)
        await flow.perform(.askPermissions)
        XCTAssertEqual(flow.secondaryAction, .useSimulation)
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .permissions, "Không có Bluetooth thì không vào được bước nối thật")

        await flow.perform(.useSimulation)
        XCTAssertEqual(flow.step, .place)
        XCTAssertTrue(monitor.isSimulated)
        await waitUntil { self.monitor.status != nil }

        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .contacts)
        await flow.perform(.finish("Bỏ qua"))
        XCTAssertTrue(flow.isFinished)
    }

    func testNotificationsDeniedStillGoesOn() async {
        permissions.notificationAnswer = .denied
        let flow = makeFlow()
        await flow.perform(.proceed)
        await flow.perform(.askPermissions)
        XCTAssertEqual(flow.primaryAction, .proceed)
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .device)
    }

    func testPhoneWithoutBluetoothOnlyOffersSimulation() async {
        permissions.bluetooth = .unavailable
        let flow = makeFlow()
        await flow.perform(.proceed)
        XCTAssertEqual(flow.primaryAction, .useSimulation)
        XCTAssertNil(flow.secondaryAction)
        await flow.perform(.useSimulation)
        XCTAssertEqual(flow.step, .place)
    }

    func testChosenSimulationIsRememberedUntilSwitchingToRealDevice() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.useSimulation)
        XCTAssertTrue(defaults.bool(forKey: DeviceLinkFactory.simulationChosenKey))
        XCTAssertTrue(DeviceLinkFactory.make(arguments: ["App"], environment: [:], simulationChosen: true).isSimulated)
        monitor.connectDevice()
        XCTAssertFalse(defaults.bool(forKey: DeviceLinkFactory.simulationChosenKey))
    }

    // MARK: - Tiêu chí 1: đã xong thì không hiện lại

    func testFinishedOnboardingIsNotShownAgain() async {
        await finishWithSimulation(makeFlow())
        let reopened = makeFlow()
        XCTAssertTrue(reopened.isFinished)
        await reopened.appeared()
        XCTAssertTrue(reopened.isFinished)
    }

    func testUnfinishedOnboardingShowsAgainFromStart() async {
        await makeFlow().perform(.proceed)
        let reopened = makeFlow()
        XCTAssertFalse(reopened.isFinished)
        XCTAssertEqual(reopened.step, .intro)
    }

    func testFinishedAppStartsMonitoringOnLaunch() async {
        await finishWithSimulation(makeFlow())
        link = ScriptedLink()
        monitor = makeMonitor(link)
        await makeFlow().appeared()
        XCTAssertEqual(link.starts, 1)
    }

    func testMockDeviceSkipsWithoutMarkingDone() {
        XCTAssertTrue(makeFlow(skip: true).isFinished)
        XCTAssertFalse(makeFlow().isFinished, "-mockDevice không được làm mất Bắt đầu lần đầu của bản thật")
    }

    func testMockDeviceArgumentAlsoSkipsOnboardingInApp() {
        XCTAssertTrue(DeviceLinkFactory.wantsSimulation(arguments: ["App", "-mockDevice"], environment: [:]))
    }

    // MARK: - Quên thiết bị

    func testForgetDeviceReturnsToConnectStepAndDoesNotAutoReconnect() async {
        let flow = makeFlow()
        await finishWithSimulation(flow)
        monitor.connectDevice()
        await deviceAnswers()
        let startsBefore = link.starts

        DeviceSettings(monitor: monitor).forgetDevice()
        XCTAssertFalse(flow.isFinished)
        XCTAssertEqual(flow.step, .device)
        XCTAssertEqual(flow.devicePhase, .ready)
        XCTAssertEqual(flow.primaryAction, .search("Nối thiết bị"))
        XCTAssertEqual(link.starts, startsBefore, "Tự dò sẽ nối lại đúng mạch vừa quên")
        XCTAssertFalse(flow.canGoBack, "Các bước trước đã làm rồi")

        let reopened = makeFlow()
        XCTAssertFalse(reopened.isFinished)
        XCTAssertEqual(reopened.step, .device)

        await flow.perform(.search("Nối thiết bị"))
        XCTAssertEqual(link.starts, startsBefore + 1)
    }

    func testAfterForgetFinishingAgainIsRemembered() async {
        let flow = makeFlow()
        await finishWithSimulation(flow)
        monitor.onDeviceForgotten?()
        await flow.perform(.useSimulation)
        XCTAssertTrue(flow.canGoBack)
        await flow.perform(.finish("Xong"))
        XCTAssertTrue(makeFlow().isFinished)
        XCTAssertEqual(makeFlow().step, .intro)
    }

    // MARK: - Các tình huống ở bước nối

    func testPairingCodeIsShownBeforeAndDuringSearch() async {
        let flow = await flowAtDeviceStep()
        XCTAssertEqual(flow.devicePhase, .ready)
        XCTAssertEqual(link.starts, 0)
        XCTAssertTrue(flow.screen.message.contains("246810"))
        await flow.perform(.search("Nối thiết bị"))
        XCTAssertEqual(link.starts, 1)
        XCTAssertEqual(flow.devicePhase, .searching)
        XCTAssertTrue(flow.screen.message.contains("246810"))
        XCTAssertNil(flow.primaryAction)
        XCTAssertEqual(flow.secondaryAction, .useSimulation, "Đang dò vẫn phải có lối mô phỏng")
    }

    func testNoDeviceFoundAfterTimeoutOffersSearchAgain() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        await waitUntil { self.monitor.connection == .connecting }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        flow.tick(now: start)
        flow.tick(now: start.addingTimeInterval(OnboardingFlow.searchTimeout - 1))
        XCTAssertEqual(flow.devicePhase, .searching)
        flow.tick(now: start.addingTimeInterval(OnboardingFlow.searchTimeout))
        XCTAssertEqual(flow.devicePhase, .notFound)
        XCTAssertEqual(flow.primaryAction, .search("Dò lại"))
        XCTAssertEqual(flow.secondaryAction, .useSimulation)

        let stopsBefore = link.stops
        await flow.perform(.search("Dò lại"))
        XCTAssertEqual(link.starts, 2, "Dò lại phải dò thật, kể cả khi link vẫn đang ở trạng thái đang nối")
        XCTAssertEqual(link.stops, stopsBefore + 1)
        XCTAssertEqual(flow.devicePhase, .searching)
    }

    func testDeviceFoundAfterTimeoutStillConnects() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        await waitUntil { self.monitor.connection == .connecting }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        flow.tick(now: start)
        flow.tick(now: start.addingTimeInterval(60))
        XCTAssertEqual(flow.devicePhase, .notFound)
        await deviceAnswers()
        XCTAssertEqual(flow.devicePhase, .connected)
        XCTAssertEqual(flow.primaryAction, .proceed)
    }

    func testWrongPairingCodeShowsLinkReasonAndRetries() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        let reason = "Không ghép đôi được với xe. Hãy kiểm tra mã ghép đôi rồi thử lại."
        link.set(.disconnected(reason))
        await waitUntil { self.monitor.connection == .disconnected(reason) }
        XCTAssertEqual(flow.devicePhase, .failed(reason))
        XCTAssertEqual(flow.screen.message, reason)
        XCTAssertTrue(flow.screen.isProblem)
        XCTAssertEqual(flow.primaryAction, .search("Thử lại"))
        XCTAssertEqual(flow.secondaryAction, .useSimulation)
        await flow.perform(.search("Thử lại"))
        XCTAssertEqual(link.starts, 2)
    }

    func testOldFirmwareIsAFailureWithWorkingRetry() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        link.set(.needsFirmwareUpdate)
        await waitUntil { self.monitor.connection == .needsFirmwareUpdate }
        XCTAssertEqual(flow.primaryAction, .search("Thử lại"))
        await flow.perform(.search("Thử lại"))
        XCTAssertEqual(link.starts, 2)
    }

    func testBluetoothOffDuringSearchRestartsTheTimeout() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        await waitUntil { self.monitor.connection == .connecting }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        flow.tick(now: start)
        link.set(.disconnected("Bluetooth đang tắt."))
        await waitUntil { self.monitor.connection != .connecting }
        flow.tick(now: start.addingTimeInterval(100))
        link.set(.connecting)
        await waitUntil { self.monitor.connection == .connecting }
        flow.tick(now: start.addingTimeInterval(101))
        XCTAssertEqual(flow.devicePhase, .searching)
    }

    func testSimulationCanSwitchBackToRealDevice() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.useSimulation)
        flow.back()
        XCTAssertEqual(flow.devicePhase, .simulated)
        XCTAssertEqual(flow.primaryAction, .proceed)
        XCTAssertEqual(flow.secondaryAction, .search("Nối thiết bị"))
        await flow.perform(.search("Nối thiết bị"))
        XCTAssertFalse(monitor.isSimulated)
        XCTAssertEqual(flow.devicePhase, .searching)
    }

    func testSearchProgressStaysWithinTheDial() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        await waitUntil { self.monitor.connection == .connecting }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        flow.tick(now: start)
        flow.tick(now: start.addingTimeInterval(OnboardingFlow.searchTimeout / 2))
        XCTAssertEqual(flow.searchProgress, 0.5, accuracy: 0.001)
        flow.tick(now: start.addingTimeInterval(OnboardingFlow.searchTimeout * 3))
        XCTAssertEqual(flow.searchProgress, 0, "Đã báo không thấy thì hết vòng")
    }

    // MARK: - Tiêu chí 2: từ chối quyền có nút mở Cài đặt

    func testDeniedBluetoothOpensSettings() async {
        permissions.bluetoothAnswer = .denied
        let flow = makeFlow()
        await flow.perform(.proceed)
        await flow.perform(.askPermissions)
        XCTAssertEqual(flow.primaryAction, .openSettings)
        XCTAssertEqual(flow.primaryAction?.title, "Mở Cài đặt")
        await flow.perform(.openSettings)
        XCTAssertEqual(permissions.settingsOpened, 1)
    }

    func testPermissionGrantedInSettingsIsPickedUpOnReturn() async {
        permissions.bluetoothAnswer = .denied
        let flow = makeFlow()
        await flow.perform(.proceed)
        await flow.perform(.askPermissions)
        permissions.bluetooth = .granted
        await flow.refreshPermissions()
        XCTAssertEqual(flow.primaryAction, .proceed)
    }

    func testBluetoothDeniedOnDeviceStepOffersSettingsAndSimulation() async {
        permissions.bluetooth = .denied
        let flow = makeFlow()
        monitor.onDeviceForgotten?()
        XCTAssertEqual(flow.devicePhase, .denied)
        XCTAssertEqual(flow.primaryAction, .openSettings)
        XCTAssertEqual(flow.secondaryAction, .useSimulation)
    }

    // MARK: - Nơi lắp

    func testPlaceStartsFromDeviceValueAndSendsOnlyWhenChanged() async {
        let flow = await flowAtDeviceStep()
        await connect(flow)
        await flow.perform(.proceed)
        XCTAssertFalse(flow.placeHome)
        await flow.perform(.proceed)
        XCTAssertTrue(link.sent.isEmpty, "Không đổi thì không gửi lệnh")
        flow.back()
        flow.choosePlace(home: true)
        XCTAssertEqual(flow.screen.dialBottom, "NHÀ")
        await flow.perform(.proceed)
        XCTAssertEqual(link.sent, [DeviceCommand.setPlace(home: true).payload])
        XCTAssertEqual(flow.step, .contacts)
    }

    func testPlaceSendFailureStaysAndRetries() async {
        let flow = await flowAtDeviceStep()
        await connect(flow)
        await flow.perform(.proceed)
        flow.choosePlace(home: true)
        link.sendFails = true
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .place)
        XCTAssertNotNil(flow.placeError)
        XCTAssertEqual(flow.primaryAction, .retryPlace)
        link.sendFails = false
        await flow.perform(.retryPlace)
        XCTAssertEqual(flow.step, .contacts)
        XCTAssertNil(flow.placeError)
    }

    // MARK: - Người thân

    func testContactsStepSaysDoneOnceSomeoneIsAdded() async {
        let flow = makeFlow()
        await flow.perform(.useSimulation)
        await flow.perform(.proceed)
        XCTAssertEqual(flow.step, .contacts)
        XCTAssertNil(flow.primaryAction, "Nút chính là Thêm người thân của ContactsView")
        contacts.add(name: "Mẹ", phone: "0900 000 001")
        XCTAssertEqual(flow.secondaryAction, .finish("Xong"))
    }

    // MARK: - Tiêu chí 3: không có nút nào không làm gì

    private func assertWorks(_ action: OnboardingAction?, _ flow: OnboardingFlow,
                             file: StaticString = #filePath, line: UInt = #line) async {
        guard let action else { return XCTFail("Thiếu nút", file: file, line: line) }
        let before = fingerprint(flow)
        await flow.perform(action)
        XCTAssertNotEqual(before, fingerprint(flow), "Nút \(action.title) không làm gì", file: file, line: line)
    }

    private func fingerprint(_ flow: OnboardingFlow) -> String {
        "\(flow.step) \(flow.devicePhase) \(flow.isFinished) \(link.starts) \(permissions.settingsOpened) "
            + "\(permissions.requests.count) \(String(describing: flow.placeError))"
    }

    func testEveryButtonOnTheHappyPathDoesSomething() async {
        let flow = makeFlow()
        await assertWorks(flow.primaryAction, flow)  // Tiếp tục ở Giới thiệu
        await assertWorks(flow.primaryAction, flow)  // Cho phép
        await assertWorks(flow.primaryAction, flow)  // Tiếp tục
        await assertWorks(flow.primaryAction, flow)  // Nối thiết bị
        link.set(.disconnected("Không nối được."))
        await waitUntil { self.monitor.connection == .disconnected("Không nối được.") }
        await assertWorks(flow.primaryAction, flow)  // Thử lại
        await deviceAnswers()
        await assertWorks(flow.primaryAction, flow)  // Tiếp tục
        await assertWorks(flow.primaryAction, flow)  // Nơi lắp
        await assertWorks(flow.secondaryAction, flow)  // Bỏ qua
        XCTAssertTrue(flow.isFinished)
    }

    func testEveryButtonOnTheDeniedPathDoesSomething() async {
        permissions.bluetoothAnswer = .denied
        let flow = makeFlow()
        await assertWorks(flow.primaryAction, flow)  // Tiếp tục ở Giới thiệu
        await assertWorks(flow.primaryAction, flow)  // Cho phép
        await assertWorks(flow.primaryAction, flow)  // Mở Cài đặt
        await assertWorks(flow.secondaryAction, flow)  // Dùng mô phỏng
        await assertWorks(flow.primaryAction, flow)  // Nơi lắp
        await assertWorks(flow.secondaryAction, flow)  // Bỏ qua
        XCTAssertTrue(flow.isFinished)
    }

    func testNotFoundButtonsDoSomething() async {
        let flow = await flowAtDeviceStep()
        await flow.perform(.search("Nối thiết bị"))
        await waitUntil { self.monitor.connection == .connecting }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        flow.tick(now: start)
        flow.tick(now: start.addingTimeInterval(OnboardingFlow.searchTimeout))
        await assertWorks(flow.primaryAction, flow)  // Dò lại
        await assertWorks(flow.secondaryAction, flow)  // Dùng mô phỏng
    }
}
