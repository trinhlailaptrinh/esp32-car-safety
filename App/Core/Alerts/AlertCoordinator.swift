import Foundation
import Observation

/// Quyết định khi nào hú còi, gửi thông báo và giữ màn báo động, từ khung trạng thái và tình trạng kết nối.
/// Âm thanh và thông báo thật nằm sau giao thức để test không đụng hệ thống.
@MainActor
@Observable
final class AlertCoordinator {
    private(set) var alarm: AlarmType = .none
    private(set) var silenced = false
    /// Mất kết nối: mức báo động là của khung cuối, không phải hiện tại.
    private(set) var linkLost = false
    /// Người dùng đã xác nhận khi không gửi được lệnh tới mạch: trả lại màn chính tới khi có khung mới.
    private var dismissedWhileLost = false

    @ObservationIgnored private let sound: any AlarmSounding
    @ObservationIgnored private let notifications: any NotificationScheduling
    /// Mức đang kêu, tính cả tắt tiếng.
    @ObservationIgnored private var sounding: AlarmType = .none
    /// Mức đã gửi thông báo, chỉ gửi lại khi vượt mức này.
    @ObservationIgnored private var notified: AlarmType = .none
    @ObservationIgnored private var placeHome = false

    init(sound: any AlarmSounding, notifications: any NotificationScheduling) {
        self.sound = sound
        self.notifications = notifications
    }

    var showsAlarmScreen: Bool { alarm != .none && !silenced && !dismissedWhileLost }

    /// Dòng ghi trên màn báo động khi không còn số đo mới.
    var linkLostNotice: String? {
        guard linkLost && alarm != .none else { return nil }
        return "Mất kết nối với \(placeHome ? "thiết bị" : "xe"). Đây là số đo cuối, nguy hiểm có thể vẫn còn."
    }

    func update(_ status: DeviceStatus) {
        alarm = status.alarm
        silenced = status.silenced
        placeHome = status.placeHome
        dismissedWhileLost = false

        let target: AlarmType = status.silenced ? .none : status.alarm
        if target > notified { notifications.schedule(.alarm(target, atHome: placeHome)) }
        notified = target
        setSounding(target)
    }

    func connectionChanged(to new: LinkConnection) {
        switch new {
        case .connected:
            linkLost = false
        case .connecting, .signalLost, .disconnected:
            guard !linkLost else { return }
            linkLost = true
            // Không dừng còi, không đổi `alarm`: mất kết nối không có nghĩa là hết nguy hiểm.
            if alarm != .none {
                notifications.schedule(.linkLostDuringAlarm(alarm, atHome: placeHome))
            } else if placeHome {
                // Ở xe đã có nhắc rời xe sau 15 giây
                notifications.schedule(.linkLost)
            }
        case .needsFirmwareUpdate:
            // Không đọc được mạch này: bỏ số cũ thay vì để người dùng tin vào nó
            reset()
        }
    }

    /// Tắt còi ngay khi bấm. Còn kết nối thì khung sau của mạch quyết định: chưa nhận lệnh thì kêu lại.
    func acknowledge() {
        setSounding(.none)
        if linkLost { dismissedWhileLost = true }
    }

    /// Đổi nguồn dữ liệu: mọi thứ biết về nguồn cũ không còn giá trị.
    func reset() {
        alarm = .none
        silenced = false
        linkLost = false
        dismissedWhileLost = false
        placeHome = false
        notified = .none
        setSounding(.none)
    }

    private func setSounding(_ target: AlarmType) {
        guard target != sounding else { return }
        sounding = target
        if target == .none { sound.stop() } else { sound.play(target, atHome: placeHome) }
    }
}
