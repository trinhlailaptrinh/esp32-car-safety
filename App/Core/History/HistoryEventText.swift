import Foundation

/// Sự kiện đã đọc ra khỏi kho, không còn dính SwiftData.
nonisolated struct HistoryEntry: Equatable, Identifiable, Sendable {
    let id: String
    let at: Date
    let code: Int
    let arg: Int
    let value: Int
    let fromDeviceLog: Bool

    var title: String { HistoryEventText.title(code: code, arg: arg, value: value) }
    var detail: String? { HistoryEventText.detail(code: code, arg: arg, value: value) }
    var mark: HistoryEventMark { HistoryEventMark(code: code, arg: arg) }
}

/// Mã sự kiện do app tự sinh, đặt xa dải `type` của giao thức (u8 từ 1).
nonisolated enum HistoryAppEvent {
    static let linkLost = 1001
    static let linkRestored = 1002
    /// Báo người thân: `arg` = số Telegram, `value` = số Zalo.
    static let relativesAlerted = 1003
    /// Báo người thân lỗi: `arg` = `RelativeFailure.rawValue`.
    static let relativesFailed = 1004
    static let relativesSimulated = 1005
}

/// Dấu hình dạng trên dòng thời gian: sự kiện phân biệt bằng hình và chữ, không bằng màu.
nonisolated enum HistoryEventMark: Equatable, Sendable {
    case alarm, safe, park, power, service, fault, link, unknown

    init(code: Int, arg: Int) {
        switch code {
        case Int(LogEventType.alarmChanged.rawValue): self = arg == 0 ? .safe : .alarm
        case Int(LogEventType.parkChanged.rawValue), Int(LogEventType.autoParked.rawValue): self = .park
        case Int(LogEventType.powerOn.rawValue): self = .power
        case Int(LogEventType.acknowledged.rawValue), Int(LogEventType.calibrated.rawValue),
             Int(LogEventType.sensorToggled.rawValue): self = .service
        case Int(LogEventType.sensorFault.rawValue): self = .fault
        case HistoryAppEvent.linkLost, HistoryAppEvent.linkRestored: self = .link
        case HistoryAppEvent.relativesAlerted, HistoryAppEvent.relativesFailed,
             HistoryAppEvent.relativesSimulated: self = .service
        default: self = .unknown
        }
    }
}

nonisolated enum HistoryEventText {
    static func title(code: Int, arg: Int, value: Int) -> String {
        switch code {
        case HistoryAppEvent.linkLost: return "Mất kết nối"
        case HistoryAppEvent.linkRestored: return "Nối lại thiết bị"
        case HistoryAppEvent.relativesAlerted: return "Đã báo người thân"
        case HistoryAppEvent.relativesSimulated: return "Đã báo (mô phỏng)"
        case HistoryAppEvent.relativesFailed:
            return "Không gửi được: " + (RelativeFailure(rawValue: arg) ?? .other).text
        default: break
        }
        guard let raw = UInt8(exactly: code), let type = LogEventType(rawValue: raw) else {
            return "Sự kiện lạ (mã \(code))"
        }
        switch type {
        case .alarmChanged:
            guard arg != 0 else { return "Về an toàn" }
            return UInt8(exactly: arg).flatMap(AlarmType.init(rawValue:))?.title ?? "Báo động (mức \(arg))"
        case .parkChanged: return arg == 1 ? "Bật đỗ xe" : "Tắt đỗ xe"
        case .autoParked: return "Tự đỗ xe vì mất Bluetooth"
        case .acknowledged: return arg == 1 ? "Xác nhận trên app" : "Xác nhận bằng nút"
        case .calibrated: return arg == 1 ? "Hiệu chuẩn đạt" : "Hiệu chuẩn lỗi"
        case .sensorToggled:
            return "\(value == 1 ? "Bật" : "Tắt") \(arg == 1 ? "radar" : "cảm biến khí")"
        case .powerOn: return "Bật nguồn"
        case .sensorFault: return arg == 1 ? "Lỗi radar" : "Lỗi cảm biến khí"
        }
    }

    /// Giá trị bên phải dòng sự kiện, nếu có.
    static func detail(code: Int, arg: Int, value: Int) -> String? {
        switch code {
        case Int(LogEventType.alarmChanged.rawValue): "\(value) ppm"
        case HistoryAppEvent.relativesAlerted: "Telegram: \(arg), Zalo: \(value)"
        case HistoryAppEvent.linkRestored: value > 0 ? "\(value) sự kiện" : nil
        default: nil
        }
    }

    /// Giờ của hôm nay chỉ cần HH:mm; ngày khác kèm ngày/tháng để không đọc nhầm.
    static func clock(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        return String(format: "%02d/%02d ", parts.day ?? 0, parts.month ?? 0) + time
    }
}
