import Foundation

/// Cảm biến người dùng bật tắt được trên màn Thiết bị.
nonisolated enum DeviceSensor: Sendable {
    case gas, radar

    var name: String { self == .gas ? "cảm biến khí" : "radar" }

    func command(on: Bool) -> DeviceCommand { self == .gas ? .setGasSensor(on) : .setRadar(on) }

    func isOn(_ s: DeviceStatus) -> Bool { self == .gas ? s.gasOn : s.radarOn }

    /// Tình trạng thật đọc từ khung trạng thái: chữ và biểu tượng, không chỉ dựa vào màu.
    func condition(_ s: DeviceStatus) -> (text: String, symbol: String) {
        switch self {
        case .gas:
            if !s.gasOn { return ("Đang tắt", "pause.circle") }
            if s.gasFault { return ("Không đọc được, kiểm tra dây", "exclamationmark.triangle") }
            if s.warmupSec > 0 { return ("Đang làm nóng, còn \(s.warmupSec) giây", "hourglass") }
            if !s.gasValid { return ("Đang làm nóng", "hourglass") }
            if s.needsCalibration { return ("Đang chạy, nên hiệu chuẩn", "exclamationmark.circle") }
            return ("Đang chạy", "checkmark.circle")
        case .radar:
            if !s.radarOn { return ("Đang tắt", "pause.circle") }
            if s.radarSilent { return ("Không phản hồi, kiểm tra dây", "exclamationmark.triangle") }
            return (s.present ? "Đang chạy, thấy có người" : "Đang chạy, không thấy người", "checkmark.circle")
        }
    }
}

/// Logic màn Thiết bị: tắt cảm biến phải xác nhận, đổi nơi lắp, quên thiết bị.
@MainActor
@Observable
final class DeviceSettings {
    /// Cảm biến đang chờ người dùng xác nhận tắt.
    private(set) var pendingOff: DeviceSensor?

    private let monitor: VehicleMonitor

    init(monitor: VehicleMonitor) {
        self.monitor = monitor
    }

    var confirmationTitle: String {
        "Tắt \(pendingOff?.name ?? "cảm biến")?"
    }

    var confirmationMessage: String {
        "Khi tắt, \(pendingOff?.name ?? "cảm biến") sẽ không báo động. "
            + "Thiết bị tự bật lại sau lần khởi động tới."
    }

    /// Bật thì gửi ngay; tắt thì chờ xác nhận.
    func setSensor(_ sensor: DeviceSensor, on: Bool) {
        if on {
            pendingOff = nil
            monitor.send(sensor.command(on: true))
        } else {
            pendingOff = sensor
        }
    }

    func confirmOff() {
        guard let sensor = pendingOff else { return }
        pendingOff = nil
        monitor.send(sensor.command(on: false))
    }

    func cancelOff() { pendingOff = nil }

    func setPlace(home: Bool) {
        guard let status = monitor.status, status.placeHome != home else { return }
        monitor.send(.setPlace(home: home))
    }

    func setAutoPark(_ on: Bool) {
        guard let status = monitor.status, status.autoParkOn != on else { return }
        monitor.send(.setAutoPark(on))
    }

    func forgetDevice() { monitor.forgetDevice() }
}
