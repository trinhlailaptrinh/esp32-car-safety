import Foundation

/// Mức báo động, khớp với `alarmName()` trong firmware.
enum AlarmType: String, Codable, Comparable {
    case none = "NONE"
    case gasWarn = "GAS_WARN"
    case person = "PERSON"
    case gasDanger = "GAS_DANGER"
    case critical = "CRITICAL"

    private var rank: Int {
        switch self {
        case .none: 0
        case .gasWarn: 1
        case .person: 2
        case .gasDanger: 3
        case .critical: 4
        }
    }

    static func < (a: AlarmType, b: AlarmType) -> Bool { a.rank < b.rank }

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

/// Dữ liệu trả về từ `GET /api/status` của ESP32.
struct DeviceStatus: Codable, Equatable {
    var alarm: AlarmType
    var silenced: Bool
    var warmup: Int
    var valid: Bool
    var co: Double
    var lpg: Double
    var ch4: Double
    var ratio: Double
    var r0: Double
    var volt: Double
    var present: Bool
    var dist: Int
    var radarUart: Bool
    var parked: Bool
    var grace: Int
    var gas: Int
    // Firmware cũ chưa có hai trường này -> coi như đang bật
    var gasOn: Bool
    var radarOn: Bool

    var flammable: Double { max(lpg, ch4) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        alarm = (try? c.decode(AlarmType.self, forKey: .alarm)) ?? .none
        silenced = try c.decode(Bool.self, forKey: .silenced)
        warmup = try c.decode(Int.self, forKey: .warmup)
        valid = try c.decode(Bool.self, forKey: .valid)
        co = try c.decode(Double.self, forKey: .co)
        lpg = try c.decode(Double.self, forKey: .lpg)
        ch4 = try c.decode(Double.self, forKey: .ch4)
        ratio = try c.decode(Double.self, forKey: .ratio)
        r0 = try c.decode(Double.self, forKey: .r0)
        volt = try c.decode(Double.self, forKey: .volt)
        present = try c.decode(Bool.self, forKey: .present)
        dist = try c.decode(Int.self, forKey: .dist)
        radarUart = try c.decode(Bool.self, forKey: .radarUart)
        parked = try c.decode(Bool.self, forKey: .parked)
        grace = try c.decode(Int.self, forKey: .grace)
        gas = try c.decode(Int.self, forKey: .gas)
        gasOn = try c.decodeIfPresent(Bool.self, forKey: .gasOn) ?? true
        radarOn = try c.decodeIfPresent(Bool.self, forKey: .radarOn) ?? true
    }
}
