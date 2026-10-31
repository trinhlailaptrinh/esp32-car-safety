import Foundation

/// Mức báo động, số trùng byte `alarm` của khung trạng thái (docs/GIAO_THUC_BLE.md).
nonisolated enum AlarmType: UInt8, Comparable, Sendable {
    case none = 0
    case gasWarn = 1
    case person = 2
    case gasDanger = 3
    case critical = 4

    static func < (a: AlarmType, b: AlarmType) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .none: "An toàn"
        case .gasWarn: "Cảnh báo khí độc"
        case .person: "CÓ NGƯỜI BỊ BỎ QUÊN TRÊN XE"
        case .gasDanger: "KHÍ ĐỘC NGUY HIỂM"
        case .critical: "CÓ NGƯỜI + KHÍ ĐỘC!"
        }
    }

    /// Hướng dẫn tài xế xử lý.
    var advice: String {
        switch self {
        case .none: "Mọi thứ bình thường."
        case .gasWarn: "Hạ kính xe, bật quạt lấy gió ngoài. Kiểm tra mùi khí thải hoặc gas."
        case .person: "Quay lại xe ngay, mở cửa và kiểm tra hàng ghế sau."
        case .gasDanger: "Dừng xe an toàn, tắt máy, mở hết cửa và rời khỏi xe."
        case .critical: "Mở cửa xe NGAY, đưa người ra ngoài nơi thoáng khí. Gọi 115 nếu cần."
        }
    }

    /// Nhãn nút xác nhận: báo người phải kiểm tra xe, báo khí chỉ tắt tiếng.
    var acknowledgeTitle: String {
        self == .person || self == .critical ? "Đã kiểm tra xe" : "Tắt tiếng 5 phút"
    }

    /// Câu đọc bằng giọng nói.
    var speech: String {
        switch self {
        case .none: ""
        case .gasWarn: "Cảnh báo. Phát hiện khí độc trong xe. Hãy mở cửa kính."
        case .person: "Cảnh báo. Có người bị bỏ quên trên xe. Hãy quay lại kiểm tra ngay."
        case .gasDanger: "Nguy hiểm. Khí độc vượt mức an toàn. Hãy dừng xe và mở cửa."
        case .critical: "Nguy cấp. Có người trên xe và có khí độc. Mở cửa xe ngay lập tức."
        }
    }

    /// Mẫu tiếng còi (bật, tắt) tính bằng giây, giống còi trên mạch.
    var beepPattern: (on: Double, off: Double) {
        switch self {
        case .none: (0, 0)
        case .gasWarn: (0.2, 1.8)
        case .person: (0.5, 0.5)
        case .gasDanger: (0.15, 0.15)
        case .critical: (1.0, 0.05)
        }
    }
}

/// Mức khí, số trùng byte `gasLevel` của khung trạng thái.
nonisolated enum GasLevel: UInt8, Comparable, Sendable {
    case ok = 0
    case warn = 1
    case danger = 2

    static func < (a: GasLevel, b: GasLevel) -> Bool { a.rawValue < b.rawValue }
}
