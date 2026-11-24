import Foundation

/// Lời giải thích cố định của Báo người thân, dùng chung màn giải thích và màn Người thân.
enum RelativeAlertCopy {
    static let limitsTitle = "Giới hạn của Báo người thân"
    static let limits = [
        "Cần có Telegram hoặc Zalo.",
        "Cần nối bot cho từng người thân, và người thân phải bật thông báo cho bot.",
        "iPhone phải còn nối với thiết bị và có mạng thì mới gửi được.",
        "Đây là lớp nhắc thêm, không thay việc tự kiểm tra xe.",
    ]
    static let unconfirmed = "chưa xác nhận"
    static let reminder = "Đã hơn \(RelativeAlertSettings.reminderDays) ngày chưa gửi tin thử. Hãy gửi lại để chắc người thân vẫn nhận được."
}
