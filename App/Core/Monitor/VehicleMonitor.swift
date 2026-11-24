import Foundation
import Observation
import UIKit

/// Phần nối với hệ thống của `VehicleMonitor`, thay được trong test.
struct MonitorServices {
    var notifications: any NotificationScheduling
    var sound: any AlarmSounding
    var keepScreenOn: @MainActor (Bool) -> Void
    var installSounds: @MainActor () -> Void

    static func live() -> MonitorServices {
        MonitorServices(
            notifications: SystemNotifications(),
            sound: AlertPlayer(),
            keepScreenOn: { UIApplication.shared.isIdleTimerDisabled = $0 },
            installSounds: {
                Task.detached(priority: .utility) {
                    guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
                    else { return }
                    try? SirenSound.installIfNeeded(library: library)
                }
            })
    }
}

/// Trung tâm giám sát: nghe `DeviceLink`, giữ trạng thái cho màn hình, chuyển sự kiện cho báo động và nhắc rời xe.
@MainActor
@Observable
final class VehicleMonitor {
    private(set) var status: DeviceStatus?
    private(set) var connection: LinkConnection
    private(set) var lastUpdate: Date?
    var errorMessage: String?
    /// Một lệnh đang gửi tới thiết bị, dùng để khóa nút tránh bấm liên tục.
    private(set) var busy = false
    /// Kịch bản đang chạy khi dùng bản Mô phỏng.
    private(set) var scenario: SimulatedScenario?
    private(set) var isSimulated: Bool
    /// Tăng mỗi lần bấm nút xác nhận trên màn báo động; khung tab dựa vào đây để đưa về Giám sát.
    private(set) var acknowledgeCount = 0

    /// Có báo động chưa tắt tiếng: màn báo động phải chiếm màn hình.
    var showsAlarmScreen: Bool { alerts.showsAlarmScreen }
    var linkLostNotice: String? { alerts.linkLostNotice }

    /// Mạch thật đang không nối: có lỗi app không tự thoát được (ví dụ sai mã ghép đôi) nên cho người dùng thử lại.
    var canRetryConnection: Bool {
        if !isSimulated, case .disconnected = connection { return true }
        return false
    }

    var voiceEnabled: Bool {
        didSet {
            UserDefaults.standard.set(voiceEnabled, forKey: "voice")
            services.sound.voiceEnabled = voiceEnabled
        }
    }

    let historyFeed: HistoryFeed
    /// `OnboardingFlow` đặt để quay lại bước nối.
    @ObservationIgnored var onDeviceForgotten: (() -> Void)?

    private var link: any DeviceLink
    private let services: MonitorServices
    private let alerts: AlertCoordinator
    private let reminder: LeftVehicleReminder
    private var statusTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    private var started = false
    private let realLink: () -> any DeviceLink
    private let deviceDefaults: UserDefaults
    let parking: ParkingLocator?
    /// Báo người thân (mục 20); `nil` khi test hay ảnh chụp không cần.
    let relativeAlerts: RelativeAlertCoordinator?
    /// Đang nối thật; bỏ cờ khi người dùng tự ngắt nên lần mất kết nối đó không ghi vị trí đỗ.
    private var wasConnected = false

    /// Mặc định kho trong bộ nhớ để test và ảnh chụp không đụng đĩa; chỉ `XeAnToanApp` truyền `.live()`.
    /// `realLink` dựng bản Bluetooth thật khi rời Mô phỏng; `deviceDefaults` là nơi nhớ mạch đã nối.
    init(link: any DeviceLink = DeviceLinkFactory.make(), services: MonitorServices = .live(),
         history: HistoryStore = .inMemory(),
         realLink: @escaping () -> any DeviceLink = { BluetoothLink(central: CoreBluetoothCentral()) },
         deviceDefaults: UserDefaults = .standard, parking: ParkingLocator? = nil,
         relativeAlerts: RelativeAlertCoordinator? = nil) {
        self.parking = parking
        self.relativeAlerts = relativeAlerts
        self.link = link
        self.realLink = realLink
        self.deviceDefaults = deviceDefaults
        self.services = services
        historyFeed = HistoryFeed(store: history)
        alerts = AlertCoordinator(sound: services.sound, notifications: services.notifications)
        reminder = LeftVehicleReminder(notifications: services.notifications)
        connection = link.connection
        isSimulated = link.isSimulated
        scenario = (link as? SimulatedLink)?.scenario
        voiceEnabled = UserDefaults.standard.object(forKey: "voice") as? Bool ?? true
        services.sound.voiceEnabled = voiceEnabled
    }

    func start() {
        guard !started else { return }
        started = true
        // Mô phỏng không cần thông báo nền, và hộp hỏi quyền sẽ che màn hình khi chạy `-mockDevice`
        if !link.isSimulated { services.notifications.requestPermission() }
        services.installSounds()
        // Để màn hình luôn sáng khi điện thoại đặt trên giá đỡ trong xe
        services.keepScreenOn(true)
        listen()
        relativeAlerts?.startTicking()
    }

    /// Ngắt theo ý người dùng: không tính là rời xe.
    func stop() {
        started = false
        wasConnected = false
        parking?.linkChanged(connected: false)
        reminder.userDisconnected()
        statusTask?.cancel()
        connectionTask?.cancel()
        link.stop()
        relativeAlerts?.stopTicking()
        services.keepScreenOn(false)
    }

    func retryConnection() {
        guard started, canRetryConnection else { return }
        link.stop()
        link.start()
    }

    /// Người dùng chọn xem thử bằng bản Mô phỏng.
    func useSimulation() {
        guard !isSimulated else { return }
        switchLink(to: SimulatedLink())
    }

    /// Rời Mô phỏng, hoặc nối lại sau khi đã quên thiết bị.
    func connectDevice() {
        if !isSimulated, started { return retryConnection() }
        switchLink(to: realLink())
    }

    /// Dò lại từ đầu, kể cả khi link vẫn đang dò: `retryConnection` chỉ chạy lúc đã ngắt.
    func searchForDevice() {
        guard started, !isSimulated else { return connectDevice() }
        link.stop()
        link.start()
        connection = link.connection  // Không để màn nối thấy lý do ngắt cũ trong lúc chờ luồng
    }

    /// Ngắt như người dùng chủ động (không nhắc rời xe), rồi quên mạch đã nhớ.
    func forgetDevice() {
        stop()
        BluetoothLink.forgetRememberedDevice(defaults: deviceDefaults)
        status = nil
        alerts.reset()
        relativeAlerts?.reset()
        connection = .disconnected("Đã quên thiết bị. Bấm Nối thiết bị để dò lại.")
        onDeviceForgotten?()
    }

    func readLog() async throws -> EventLog {
        try await link.readLog()
    }

    /// Gửi một lệnh và chờ mạch nhận, cho luồng cần biết kết quả (hiệu chuẩn).
    func perform(_ command: DeviceCommand) async throws {
        try await link.send(command)
    }

    func runScenario(_ scenario: SimulatedScenario) {
        guard let simulated = link as? SimulatedLink else { return }
        self.scenario = scenario
        alerts.reset()
        status = nil
        relativeAlerts?.reset()
        historyFeed.scenarioStarted(scenario)
        simulated.run(scenario)
    }

    /// Nút Thử lại của màn Lịch sử.
    func retryHistory() {
        historyFeed.store.retry()
        let link = link
        let latest = status
        Task { await historyFeed.retryLog(from: link, latest: latest) }
    }

    private func switchLink(to new: any DeviceLink) {
        stop()
        historyFeed.linkSwitched()
        link = new
        isSimulated = new.isSimulated
        scenario = (new as? SimulatedLink)?.scenario
        status = nil
        alerts.reset()
        relativeAlerts?.reset()
        deviceDefaults.set(new.isSimulated, forKey: DeviceLinkFactory.simulationChosenKey)
        start()
        connection = new.connection
    }

    private func listen() {
        let connections = link.connectionUpdates()
        let statuses = link.statusUpdates()
        connectionTask = Task { [weak self] in
            for await value in connections { self?.apply(value) }
        }
        statusTask = Task { [weak self] in
            for await value in statuses { self?.apply(value) }
        }
        link.start()
    }

    private func apply(_ new: LinkConnection) {
        connection = new
        trackParking(new)
        if new == .needsFirmwareUpdate { status = nil }
        // Hai luồng giao riêng nên khung cuối có thể chưa tới `status`: hỏi thẳng link
        reminder.connectionChanged(to: new, lastStatus: link.latestStatus ?? status)
        alerts.connectionChanged(to: new)
        historyFeed.connectionChanged(new, simulated: link.isSimulated)
    }

    private func trackParking(_ new: LinkConnection) {
        switch new {
        case .connected:
            wasConnected = true
            parking?.linkChanged(connected: true)
        case .needsFirmwareUpdate:
            wasConnected = false
        case .connecting, .signalLost, .disconnected:
            parking?.linkChanged(connected: false)
            guard wasConnected else { return }
            wasConnected = false
            let last = link.latestStatus ?? status
            guard let parking else { return }
            Task { await parking.recordParking(lastStatus: last) }
        }
    }

    private func apply(_ s: DeviceStatus) {
        status = s
        lastUpdate = .now
        alerts.update(s)
        relativeAlerts?.update(s, simulated: link.isSimulated)
        // Sau báo động: lỗi hay chậm ở kho lịch sử không được ảnh hưởng tới giám sát
        let link = link
        let now = Date.now
        Task { await historyFeed.received(s, from: link, at: now) }
    }

    // MARK: - Lệnh điều khiển

    /// Tắt tiếng còi (khí độc) hoặc xác nhận đã kiểm tra xe (người bị bỏ quên).
    func acknowledge() {
        acknowledgeCount += 1
        let commands = AlarmPlaybook.acknowledgeCommands(for: status)
        alerts.acknowledge()
        relativeAlerts?.acknowledge()
        send(commands)
    }

    func send(_ command: DeviceCommand) {
        send([command])
    }

    /// Gửi lần lượt, lệnh trước lỗi thì bỏ các lệnh sau.
    private func send(_ commands: [DeviceCommand]) {
        let link = link
        busy = true
        Task {
            do {
                for command in commands { try await link.send(command) }
            } catch { errorMessage = "Không gửi được lệnh tới \(status?.placeHome == true ? "thiết bị" : "xe")." }
            busy = false
        }
    }
}
