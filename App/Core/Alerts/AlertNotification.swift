import Foundation
import UserNotifications

/// Một thông báo hệ thống, không phụ thuộc UserNotifications để logic test được bằng so sánh giá trị.
nonisolated struct AlertNotification: Equatable, Sendable {
    enum Sound: Equatable, Sendable {
        case standard
        /// Tiếng còi riêng trong Library/Sounds.
        case siren
    }

    /// Thông báo cùng mã thay thế nhau, nên báo động mới không chồng lên báo động cũ.
    static let alarmId = "alarm"
    static let connectionId = "conn"
    static let leftVehicleId = "left-vehicle"

    var id: String
    var title: String
    var body: String
    var sound: Sound
    var timeSensitive: Bool
    /// Số giây chờ, `nil` là gửi ngay.
    var delay: TimeInterval?

    static func alarm(_ alarm: AlarmType, atHome: Bool = false) -> AlertNotification {
        let book = AlarmPlaybook.make(alarm, atHome: atHome)
        return AlertNotification(id: alarmId, title: "🚨 " + (book?.title ?? alarm.title), body: book?.summary ?? alarm.advice,
                                 sound: .siren, timeSensitive: true, delay: nil)
    }

    /// Mạch không còn gửi số đo, nên app không biết báo động đã hết hay chưa.
    static func linkLostDuringAlarm(_ alarm: AlarmType, atHome: Bool = false) -> AlertNotification {
        let book = AlarmPlaybook.make(alarm, atHome: atHome)
        let title = book?.title ?? alarm.title, summary = book?.summary ?? alarm.advice
        return AlertNotification(id: alarmId, title: "🚨 Mất kết nối khi đang báo động",
                                 body: "\(title). Chưa biết đã hết nguy hiểm hay chưa. \(summary)",
                                 sound: .siren, timeSensitive: true, delay: nil)
    }

    /// Chỉ gửi khi thiết bị lắp trong nhà: ở xe đã có nhắc rời xe.
    static let linkLost = AlertNotification(
        id: connectionId, title: "Mất kết nối với thiết bị",
        body: "Không nhận được dữ liệu từ thiết bị. Hãy lại gần thiết bị và kiểm tra nguồn của mạch.",
        sound: .standard, timeSensitive: false, delay: nil)

    /// Không báo được cho người thân sau nhiều lần thử: người dùng phải tự gọi.
    static let relativeAlertFailed = AlertNotification(
        id: "relative-alert-failed", title: "Chưa báo được cho người thân",
        body: "Hãy tự gọi cho người thân hoặc số khẩn cấp ngay, và kiểm tra xe.",
        sound: .standard, timeSensitive: true, delay: nil)

    /// Thông báo đang báo động thì màn báo động đã chiếm màn hình và còi đang kêu: khi mở app chỉ lưu vào danh sách.
    /// Thông báo khác vẫn hiện như bình thường.
    static func showsBanner(id: String) -> Bool { id != alarmId }
}

/// Bọc UNUserNotificationCenter để test không đụng hệ thống.
protocol NotificationScheduling: AnyObject {
    func requestPermission()
    func schedule(_ notification: AlertNotification)
    /// Huỷ cả bản đang chờ lẫn bản đã hiện.
    func cancel(id: String)
}

final class SystemNotifications: NotificationScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func schedule(_ notification: AlertNotification) {
        center.add(Self.request(for: notification))
    }

    func cancel(id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    /// Dùng trigger của hệ thống chứ không đếm giờ trong app: app bị treo nền thì thông báo vẫn tới.
    nonisolated static func request(for n: AlertNotification) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = switch n.sound {
        case .standard: .default
        case .siren: UNNotificationSound(named: UNNotificationSoundName(SirenSound.fileName))
        }
        content.interruptionLevel = n.timeSensitive ? .timeSensitive : .active
        let trigger = n.delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        return UNNotificationRequest(identifier: n.id, content: content, trigger: trigger)
    }
}
