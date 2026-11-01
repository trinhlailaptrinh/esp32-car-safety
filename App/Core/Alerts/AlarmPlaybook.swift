import Foundation

/// Lời hướng dẫn của một mức báo động theo nơi lắp. Ở xe giữ đúng lời của `AlarmType`;
/// trong nhà không có từ nào nhắc tới xe, vì người nghe đang ở trong nhà.
nonisolated struct AlarmPlaybook: Equatable, Sendable {
    /// Số đo hiện trên màn báo động.
    struct GasReadout: Equatable, Sendable {
        var co: Int
        var flammable: Int
    }

    var alarm: AlarmType
    var title: String
    var summary: String
    var steps: [String]
    var speech: String
    var acknowledgeTitle: String
    var symbol: String
    /// Lời nói rõ hệ quả của nút chính khi nút làm nhiều hơn nhãn của nó.
    var footnote: String?

    static func make(_ alarm: AlarmType, atHome: Bool) -> AlarmPlaybook? {
        switch alarm {
        case .none: nil
        case .gasWarn: atHome ? gasWarnHome : gasWarnCar
        case .person: atHome ? personHome : personCar
        case .gasDanger: atHome ? gasDangerHome : gasDangerCar
        case .critical: atHome ? criticalHome : criticalCar
        }
    }

    /// Cảm biến khí chưa sẵn sàng thì không có số để nói; báo người thì số khí không liên quan.
    func gasReadout(for status: DeviceStatus) -> GasReadout? {
        guard alarm != .person, status.gasOn, status.gasValid else { return nil }
        return GasReadout(co: Int(status.coPpm), flammable: Int(status.flammablePpm))
    }

    /// Số đo của báo người: khoảng cách radar, không có thì chỉ nói có người.
    func presenceNote(for status: DeviceStatus) -> String? {
        guard alarm == .person, status.radarOn, !status.radarSilent else { return nil }
        let cm = Int(status.distanceCm)
        guard cm > 0 else { return "Radar thấy có người" }
        if cm < 100 { return "Radar thấy có người, cách \(cm) cm" }
        let metres = String(format: "%.1f", Double(cm) / 100).replacingOccurrences(of: ".", with: ",")
        return "Radar thấy có người, cách \(metres) m"
    }

    /// Câu đầu màn báo động: chuyện gì đang xảy ra, kèm số đo nếu có.
    func sentence(for status: DeviceStatus) -> String {
        guard let readout = gasReadout(for: status) else { return summary }
        return "CO ước lượng \(readout.co) ppm. \(summary)"
    }

    /// Mạch xoá báo người ở lần xác nhận đầu, lúc đó nguy cấp tụt còn khí nguy hiểm và còi vẫn kêu.
    /// Người lái chỉ bấm một lần nên app gửi thêm lần thứ hai để tắt tiếng.
    static func acknowledgeCommands(for status: DeviceStatus?) -> [DeviceCommand] {
        if let status, status.alarm == .critical, status.personAlarm { return [.acknowledge, .acknowledge] }
        return [.acknowledge]
    }

    // MARK: - Ở xe

    private static let gasWarnCar = AlarmPlaybook(
        alarm: .gasWarn, title: AlarmType.gasWarn.title, summary: AlarmType.gasWarn.advice,
        steps: ["Hạ kính xe xuống.", "Bật quạt lấy gió ngoài.", "Kiểm tra mùi khí thải hoặc gas."],
        speech: AlarmType.gasWarn.speech, acknowledgeTitle: "Tắt tiếng 5 phút", symbol: gasSymbol)

    private static let personCar = AlarmPlaybook(
        alarm: .person, title: AlarmType.person.title, summary: AlarmType.person.advice,
        steps: ["Quay lại xe ngay.", "Mở cửa, kiểm tra hàng ghế sau.", "Đưa người ra nơi mát, gọi 115 nếu người đó mệt."],
        speech: AlarmType.person.speech, acknowledgeTitle: "Đã kiểm tra xe", symbol: "figure.child.and.lock")

    private static let gasDangerCar = AlarmPlaybook(
        alarm: .gasDanger, title: AlarmType.gasDanger.title, summary: AlarmType.gasDanger.advice,
        steps: ["Dừng xe ở nơi an toàn.", "Tắt máy, mở hết cửa.", "Rời khỏi xe, đứng ở nơi thoáng khí."],
        speech: AlarmType.gasDanger.speech, acknowledgeTitle: "Tắt tiếng 5 phút", symbol: gasSymbol)

    private static let criticalCar = AlarmPlaybook(
        alarm: .critical, title: AlarmType.critical.title, summary: AlarmType.critical.advice,
        steps: ["Mở hết cửa xe ngay.", "Đưa người ra nơi thoáng khí.", "Gọi 115 nếu người đó mệt, khó thở hoặc lơ mơ."],
        speech: AlarmType.critical.speech, acknowledgeTitle: "Đã kiểm tra xe", symbol: "exclamationmark.triangle",
        footnote: "Nút này cũng tắt tiếng còi 5 phút. Khí có thể vẫn còn, hãy để cửa xe mở.")

    // MARK: - Trong nhà

    private static let gasWarnHome = AlarmPlaybook(
        alarm: .gasWarn, title: AlarmType.gasWarn.title,
        summary: "Phát hiện khí độc trong nhà. Hãy mở cửa sổ cho thoáng.",
        steps: ["Mở cửa sổ và cửa ra vào.", "Kiểm tra bếp gas, bình gas và bếp than.", "Có người thấy mệt thì đưa ra chỗ thoáng."],
        speech: "Cảnh báo. Phát hiện khí độc trong nhà. Hãy mở cửa sổ.",
        acknowledgeTitle: "Tắt tiếng 5 phút", symbol: gasSymbol)

    private static let personHome = AlarmPlaybook(
        alarm: .person, title: "Có người trong phòng",
        summary: "Radar thấy có người trong phòng. Hãy xem mọi người có ổn không.",
        steps: ["Vào xem người trong phòng có ổn không.", "Có người thấy mệt thì đưa ra chỗ thoáng."],
        speech: "Chú ý. Có người trong phòng. Hãy vào kiểm tra.",
        acknowledgeTitle: "Đã kiểm tra", symbol: "person.2")

    private static let gasDangerHome = AlarmPlaybook(
        alarm: .gasDanger, title: AlarmType.gasDanger.title,
        summary: "Khí độc vượt mức an toàn. Hãy mở cửa và ra khỏi nhà.",
        steps: ["Mở cửa sổ và cửa ra vào.", "Không bật lửa, không bật tắt công tắc điện.",
                "Khoá van gas nếu tới được, rồi ra khỏi nhà.", "Gọi 114 nếu còn ngửi thấy mùi gas."],
        speech: "Nguy hiểm. Khí độc vượt mức an toàn. Hãy mở cửa và ra khỏi nhà.",
        acknowledgeTitle: "Tắt tiếng 5 phút", symbol: gasSymbol)

    private static let criticalHome = AlarmPlaybook(
        alarm: .critical, title: AlarmType.critical.title,
        summary: "Mở cửa NGAY, đưa mọi người ra ngoài nơi thoáng khí. Gọi 114 hoặc 115 nếu cần.",
        steps: ["Mở hết cửa ngay.", "Đưa mọi người ra ngoài nơi thoáng khí.",
                "Không bật lửa, không bật tắt công tắc điện.", "Gọi 115 nếu có người mệt, khó thở hoặc lơ mơ."],
        speech: "Nguy cấp. Có người trong phòng và có khí độc. Hãy mở cửa, đưa mọi người ra ngoài ngay.",
        acknowledgeTitle: "Tắt tiếng 5 phút", symbol: "exclamationmark.triangle")

    private static let gasSymbol = "aqi.high"
}
