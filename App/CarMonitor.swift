import Foundation
import Observation
import UIKit

/// Nghe trạng thái thiết bị qua `DeviceLink` và phát cảnh báo khi có nguy hiểm.
@MainActor
@Observable
final class CarMonitor {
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
    var showsAlarmScreen: Bool { status.map { $0.alarm != .none && !$0.silenced } ?? false }

    /// Mạch thật đang không nối: có lỗi app không tự thoát được (ví dụ sai mã ghép đôi) nên cho người dùng thử lại.
    var canRetryConnection: Bool {
        if !isSimulated, case .disconnected = connection { return true }
        return false
    }

    var voiceEnabled: Bool {
        didSet { UserDefaults.standard.set(voiceEnabled, forKey: "voice"); alerts.voiceEnabled = voiceEnabled }
    }

    private var link: any DeviceLink
    private let askNotificationPermission: @MainActor () -> Void
    private let alerts = AlertPlayer()
    private var statusTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    private var started = false
    private var lastAlarm: AlarmType = .none
    private var notifiedOffline = false

    init(link: any DeviceLink = DeviceLinkFactory.make(),
         askNotificationPermission: @escaping @MainActor () -> Void = AlertPlayer.requestNotificationPermission) {
        self.link = link
        self.askNotificationPermission = askNotificationPermission
        connection = link.connection
        isSimulated = link.isSimulated
        scenario = (link as? SimulatedLink)?.scenario
        voiceEnabled = UserDefaults.standard.object(forKey: "voice") as? Bool ?? true
        alerts.voiceEnabled = voiceEnabled
    }

    func start() {
        guard !started else { return }
        started = true
        // Mô phỏng không cần thông báo nền, và hộp hỏi quyền sẽ che màn hình khi chạy `-mockDevice`
        if !link.isSimulated { askNotificationPermission() }
        // Để màn hình luôn sáng khi điện thoại đặt trên giá đỡ trong xe
        UIApplication.shared.isIdleTimerDisabled = true
        listen()
    }

    func stop() {
        started = false
        statusTask?.cancel()
        connectionTask?.cancel()
        link.stop()
        UIApplication.shared.isIdleTimerDisabled = false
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
        resetAlerts()
        status = nil
        simulated.run(scenario)
    }

    private func switchLink(to new: any DeviceLink) {
        stop()
        link = new
        isSimulated = new.isSimulated
        scenario = (new as? SimulatedLink)?.scenario
        status = nil
        resetAlerts()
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
        switch new {
        case .connecting:
            break
        case .connected:
            notifiedOffline = false
        case .disconnected, .signalLost:
            // Mất kết nối giữa chừng: không biết tình trạng trong xe nên phải báo tài xế
            if !notifiedOffline && status != nil {
                notifiedOffline = true
                alerts.notifyDisconnected()
            }
            resetAlerts()
        case .needsFirmwareUpdate:
            // Không đọc được mạch này: bỏ số cũ thay vì để người dùng tin vào nó
            status = nil
            resetAlerts()
        }
    }

    private func apply(_ s: DeviceStatus) {
        status = s
        lastUpdate = .now
        if s.alarm > lastAlarm && !s.silenced {
            alerts.notify(s.alarm)
        }
        lastAlarm = s.alarm
        alerts.update(alarm: s.alarm, silenced: s.silenced)
    }

    private func resetAlerts() {
        alerts.stopAll()
        lastAlarm = .none
    }

    // MARK: - Lệnh điều khiển

    /// Tắt tiếng còi (khí độc) hoặc xác nhận đã kiểm tra xe (người bị bỏ quên).
    func acknowledge() {
        alerts.stopAll()
        send(.acknowledge)
    }

    func send(_ command: DeviceCommand) {
        let link = link
        busy = true
        Task {
            do { try await link.send(command) } catch { errorMessage = "Không gửi được lệnh tới xe." }
            busy = false
        }
    }
}
