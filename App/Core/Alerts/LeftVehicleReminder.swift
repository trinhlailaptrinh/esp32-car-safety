import Foundation

/// Nhắc khi rời xe (SPEC mục 11): mất kết nối thì đặt lịch thông báo, nối lại trong 15 giây thì huỷ.
final class LeftVehicleReminder {
    static let delay: TimeInterval = 15

    private let notifications: any NotificationScheduling
    /// Đang nối thật. Bỏ cờ khi người dùng tự ngắt, nên lần mất kết nối đó không đặt lịch.
    private var wasConnected = false

    init(notifications: any NotificationScheduling) {
        self.notifications = notifications
    }

    /// `lastStatus` là khung cuối cùng nhận được; chưa có khung nào thì chưa biết nơi lắp nên không nhắc.
    func connectionChanged(to new: LinkConnection, lastStatus: DeviceStatus?) {
        switch new {
        case .connected:
            wasConnected = true
            notifications.cancel(id: AlertNotification.leftVehicleId)
        case .needsFirmwareUpdate:
            // Vẫn đọc được mạch nghĩa là người dùng còn ở cạnh xe
            wasConnected = false
            notifications.cancel(id: AlertNotification.leftVehicleId)
        case .connecting, .signalLost, .disconnected:
            guard wasConnected else { return }
            wasConnected = false
            if let lastStatus, !lastStatus.placeHome {
                notifications.schedule(Self.notification(lastStatus: lastStatus))
            }
        }
    }

    /// Gọi trước khi ngắt theo ý người dùng.
    func userDisconnected() {
        wasConnected = false
        notifications.cancel(id: AlertNotification.leftVehicleId)
    }

    /// Chỉ hú còi khi radar vừa thấy người: mỗi lần đỗ xe bình thường đều nhận thông báo này.
    static func notification(lastStatus: DeviceStatus) -> AlertNotification {
        let sawPerson = lastStatus.present
        return AlertNotification(
            id: AlertNotification.leftVehicleId,
            title: "Bạn vừa rời xe?",
            body: sawPerson ? "Radar vừa thấy người trên xe. Hãy kiểm tra hàng ghế sau."
                            : "Hãy kiểm tra hàng ghế sau.",
            sound: sawPerson ? .siren : .standard,
            timeSensitive: true,
            delay: delay)
    }
}
