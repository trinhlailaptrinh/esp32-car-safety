import Foundation

/// Đường cong datasheet MQ9: ppm = A × (Rs/R0)^B. Số A, B chép từ CarSafety/config.h.
nonisolated struct GasCurve: Equatable, Sendable {
    static let co = GasCurve(a: 599.65, b: -2.244)

    let a: Double
    let b: Double

    /// `nil` khi Rs/R0 không dùng được (0, âm, không hữu hạn): mạch chưa có số hoặc cảm biến lỗi.
    func ppm(ratio: Double) -> Double? {
        guard ratio.isFinite, ratio > 0 else { return nil }
        let value = a * pow(ratio, b)
        return value.isFinite ? value : nil
    }
}

/// Phần chữ cố định của màn Nguyên lý: thuật toán chống báo nhầm và giới hạn của hệ thống.
nonisolated enum PrincipleContent {
    /// Thời gian và ngưỡng của thuật toán, khớp CarSafety/config.h và SimulatedDevice.
    static let graceSec = 30
    static let personConfirmSec = 5
    static let gasConfirmSec = 3
    static let gasClearSec = 5
    static let hysteresisPercent = 20

    static let formula = "ppm = A × (Rs/R0)^B"

    struct Step: Equatable, Sendable {
        let value: Int
        let unit: String
        let title: String
        let detail: String
    }

    static let steps: [Step] = [
        Step(value: graceSec, unit: "s", title: "Chờ xuống xe",
             detail: "Gạt Đỗ xe xong, mạch chờ \(graceSec) giây cho mọi người ra khỏi xe."),
        Step(value: personConfirmSec, unit: "s", title: "Xác nhận người",
             detail: "Radar thấy người liên tục \(personConfirmSec) giây mới báo."),
        Step(value: gasConfirmSec, unit: "s", title: "Xác nhận khí",
             detail: "Khí vượt vạch liên tục \(gasConfirmSec) giây mới báo."),
        Step(value: gasClearSec, unit: "s", title: "Hạ mức",
             detail: "Khí dưới vạch hạ liên tục \(gasClearSec) giây mới hạ mức.")
    ]

    static let hysteresisText = "Vạch hạ thấp hơn vạch báo \(hysteresisPercent)%, số dao động quanh vạch không làm còi bật tắt liên tục."

    static let limits: [String] = [
        "ppm chỉ là ước lượng, không phải số đo chính xác.",
        "Không thay thế thiết bị báo CO đạt chuẩn.",
        "Ngoài tầm Bluetooth, iPhone không nhận được cảnh báo; còi trên mạch là lớp báo động cuối.",
        "Xe tắt máy thì ổ châm thuốc mất điện, mạch cấp từ đó cũng tắt."
    ]
}

/// Số đo trực tiếp cho màn Nguyên lý, gom từ khung trạng thái và kết nối.
nonisolated struct PrincipleLive: Equatable, Sendable {
    enum Gas: Equatable, Sendable {
        /// `recomputedCo` là ppm tính lại từ Rs/R0 bằng công thức, để học sinh so với số mạch gửi.
        case reading(ratio: Double, co: Int, flammable: Int, recomputedCo: Int?)
        case unavailable(String)
    }

    enum State: Equatable, Sendable {
        case live(gas: Gas, person: String, distance: String?)
        /// Không có số trực tiếp: kèm nhãn ngắn, câu giải thích và có cho thử lại không.
        case unavailable(badge: String, headline: String, detail: String, canRetry: Bool)
    }

    let state: State

    init(status: DeviceStatus?, connection: LinkConnection) {
        switch connection {
        case .connecting:
            state = .unavailable(badge: "Đang nối", headline: "Đang nối thiết bị.",
                                 detail: "Chờ thiết bị gửi số đo đầu tiên.", canRetry: false)
            return
        case .disconnected:
            state = .unavailable(badge: "Mất kết nối", headline: "Mất kết nối với thiết bị.",
                                 detail: "Không có số đo trực tiếp. Bật Bluetooth, lại gần mạch rồi thử lại.",
                                 canRetry: true)
            return
        case .signalLost:
            state = .unavailable(badge: "Mất tín hiệu", headline: "Thiết bị ngừng gửi số đo.",
                                 detail: "Không có số đo trực tiếp. Hãy lại gần mạch.", canRetry: false)
            return
        case .needsFirmwareUpdate:
            state = .unavailable(badge: "Cần cập nhật", headline: "Cần cập nhật firmware.",
                                 detail: "App không đọc được số đo của phiên bản firmware này.", canRetry: false)
            return
        case .connected:
            break
        }
        guard let s = status else {
            state = .unavailable(badge: "Đang nối", headline: "Đang nối thiết bị.",
                                 detail: "Chờ thiết bị gửi số đo đầu tiên.", canRetry: false)
            return
        }
        state = .live(gas: Self.gas(s), person: Self.person(s), distance: Self.distance(s))
    }

    private static func gas(_ s: DeviceStatus) -> Gas {
        if !s.gasOn { return .unavailable("Cảm biến khí đang tắt.") }
        if s.gasFault { return .unavailable("Cảm biến khí lỗi.") }
        if s.calibrating { return .unavailable("Đang hiệu chuẩn.") }
        if s.warmupSec > 0 { return .unavailable("Đang làm nóng, còn \(s.warmupSec) giây.") }
        if !s.gasValid { return .unavailable("Đang làm nóng.") }
        let recomputed = GasCurve.co.ppm(ratio: s.ratio).map { Int($0.rounded()) }
        return .reading(ratio: s.ratio, co: Int(s.coPpm), flammable: Int(s.flammablePpm), recomputedCo: recomputed)
    }

    private static func person(_ s: DeviceStatus) -> String {
        if !s.radarOn { return "Tắt" }
        if s.radarSilent { return "Lỗi" }
        return s.present ? "Có" : "Không"
    }

    private static func distance(_ s: DeviceStatus) -> String? {
        guard s.radarOn, !s.radarSilent, s.present, s.distanceCm > 0 else { return nil }
        let cm = Int(s.distanceCm)
        if cm < 100 { return "\(cm) cm" }
        return decimal(Double(cm) / 100, digits: 1) + " m"
    }

    /// Số thập phân kiểu Việt: dấu phẩy.
    static func decimal(_ value: Double, digits: Int) -> String {
        String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
    }
}
