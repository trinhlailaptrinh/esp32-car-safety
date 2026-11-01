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

    private var link: any DeviceLink
    private let services: MonitorServices
    private let alerts: AlertCoordinator
    private let reminder: LeftVehicleReminder
    private var statusTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    private var started = false

    init(link: any DeviceLink = DeviceLinkFactory.make(), services: MonitorServices = .live()) {
        self.link = link
        self.services = services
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
    }

    /// Ngắt theo ý người dùng: không tính là rời xe.
    func stop() {
        started = false
        reminder.userDisconnected()
        statusTask?.cancel()
        connectionTask?.cancel()
        link.stop()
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

    func runScenario(_ scenario: SimulatedScenario) {
        guard let simulated = link as? SimulatedLink else { return }
        self.scenario = scenario
        alerts.reset()
        status = nil
        simulated.run(scenario)
    }

    private func switchLink(to new: any DeviceLink) {
        stop()
        link = new
        isSimulated = new.isSimulated
        scenario = (new as? SimulatedLink)?.scenario
        status = nil
        alerts.reset()
        start()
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
        if new == .needsFirmwareUpdate { status = nil }
        // Hai luồng giao riêng nên khung cuối có thể chưa tới `status`: hỏi thẳng link
        reminder.connectionChanged(to: new, lastStatus: link.latestStatus ?? status)
        alerts.connectionChanged(to: new)
    }

    private func apply(_ s: DeviceStatus) {
        status = s
        lastUpdate = .now
        alerts.update(s)
    }

    // MARK: - Lệnh điều khiển

    /// Tắt tiếng còi (khí độc) hoặc xác nhận đã kiểm tra xe (người bị bỏ quên).
    func acknowledge() {
        let commands = AlarmPlaybook.acknowledgeCommands(for: status)
        alerts.acknowledge()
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
