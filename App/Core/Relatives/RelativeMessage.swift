import Foundation

/// Dựng nội dung tin báo người thân (SPEC mục 20). Hàm thuần: không gọi mạng, vị trí hay đồng hồ.
/// Gửi dạng văn bản thuần (không MarkdownV2/HTML) nên không cần escape, giữ nguyên dấu tiếng Việt và emoji.
nonisolated enum RelativeMessage {
    enum Platform: Sendable {
        case telegram, zalo

        /// Giới hạn ký tự của một tin chữ (Telegram 4096, Zalo 2000), tính theo UTF-16 cho chắc.
        var maxLength: Int {
            switch self {
            case .telegram: 4096
            case .zalo: 2000
            }
        }
    }

    struct Coordinate: Equatable, Sendable {
        var latitude: Double
        var longitude: Double
    }

    enum Place: Equatable, Sendable {
        case current(Coordinate)
        /// Vị trí đỗ xe đã ghi (mục 11) kèm giờ ghi.
        case parked(Coordinate, recordedAt: Date)
        case unknown
    }

    static let maxNameLength = 40
    static let maxPhoneLength = 20

    /// `ppm`: số đo khí chính nếu có (luôn là ước lượng).
    static func alert(
        platform: Platform, userName: String, alarm: AlarmType, at time: Date, ppm: Int?,
        place: Place, phone: String?, timeZone: TimeZone = .current
    ) -> String {
        let name = cleanName(userName)
        var parts = ["⚠️ Xe An Toàn: \(subject(alarm)) trong xe của \(name) lúc \(clock(time, timeZone))."]
        if let ppm, ppm > 0 { parts.append("Khí CO ước lượng khoảng \(ppm) ppm.") }
        parts.append(placeText(place, timeZone))
        let call = cleanPhone(phone).map { " Số của \(name): \($0)." } ?? ""
        parts.append("Hãy gọi \(name) ngay.\(call)")
        return clamp(parts.joined(separator: " "), platform.maxLength)
    }

    /// Tin thử: mời người thân bật thông báo cho bot để không lỡ tin thật.
    static func test(platform: Platform, userName: String) -> String {
        let name = cleanName(userName)
        return clamp("✅ Xe An Toàn: đây là tin thử từ \(name). Nếu bạn đọc được tin này thì bạn sẽ nhận được báo động của \(name). "
            + "Hãy bật thông báo cho bot này (đừng tắt tiếng, đừng chặn bot) để không bỏ lỡ tin khẩn.", platform.maxLength)
    }

    static func appleMapsURL(_ c: Coordinate) -> String { "https://maps.apple.com/?ll=\(coords(c))" }
    static func googleMapsURL(_ c: Coordinate) -> String { "https://www.google.com/maps?q=\(coords(c))" }

    // MARK: - Chi tiết

    private static func subject(_ alarm: AlarmType) -> String {
        switch alarm {
        case .none: "tình trạng bình thường"
        case .gasWarn: "cảm biến thấy KHÍ ĐỘC (cảnh báo)"
        case .person: "radar thấy NGƯỜI BỊ BỎ QUÊN"
        case .gasDanger: "cảm biến thấy KHÍ ĐỘC NGUY HIỂM"
        case .critical: "radar thấy NGƯỜI và cảm biến thấy KHÍ ĐỘC (NGUY CẤP)"
        }
    }

    private static func placeText(_ place: Place, _ tz: TimeZone) -> String {
        switch place {
        case .current(let c):
            "Vị trí: \(appleMapsURL(c)) · Google Maps: \(googleMapsURL(c))"
        case .parked(let c, let recordedAt):
            "Vị trí xe đỗ (ghi lúc \(clock(recordedAt, tz))): \(appleMapsURL(c)) · Google Maps: \(googleMapsURL(c))"
        case .unknown:
            "Vị trí: không xác định được vị trí."
        }
    }

    private static func coords(_ c: Coordinate) -> String {
        String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), c.latitude, c.longitude)
    }

    private static func clock(_ date: Date, _ tz: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func cleanName(_ raw: String) -> String {
        let flat = raw.components(separatedBy: .newlines).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        if flat.isEmpty { return "người dùng" }
        return flat.count > maxNameLength ? String(flat.prefix(maxNameLength)) + "…" : flat
    }

    private static func cleanPhone(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return String(t.prefix(maxPhoneLength))
    }

    /// Cắt theo ký tự nguyên (không xẻ emoji) cho tới khi vừa giới hạn UTF-16.
    private static func clamp(_ text: String, _ limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        var out = text
        while out.utf16.count > limit - 1, !out.isEmpty { out.removeLast() }
        return out + "…"
    }
}
