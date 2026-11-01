import Foundation

nonisolated enum MonitorState: Equatable, Sendable {
    case noDevice, connecting, reconnecting, linkLost, signalLost, needsFirmwareUpdate
    case alarm(AlarmType), sensorFault, calibrating, warmingUp, sensorOff, safe
}

/// Mức nhấn của mặt đồng hồ; màn hình luôn kèm chữ và biểu tượng, không chỉ dựa vào đây.
nonisolated enum MonitorTone: Sendable { case calm, warning, danger, muted }

nonisolated enum MonitorMode: Equatable, Sendable {
    case driving, waiting(seconds: Int), watching, home

    var title: String {
        switch self {
        case .driving: "Đang lái"
        case .waiting: "Đang chờ"
        case .watching: "Đang canh"
        case .home: "Trong nhà"
        }
    }

    var countdownSec: Int? {
        if case .waiting(let seconds) = self { seconds } else { nil }
    }
}

nonisolated enum MonitorReading: Equatable, Sendable {
    case live(co: Int, flammable: Int)
    /// Số cuối trước khi mất liên lạc: chỉ để tham khảo.
    case stale(co: Int, flammable: Int, note: String)
    case unavailable(String)
}

nonisolated enum MonitorAction: Equatable, Sendable {
    case none, parkSwitch(isOn: Bool), retry, connectDevice
}

nonisolated struct MonitorLamp: Equatable, Sendable {
    enum Kind: Sendable { case person, connection, parking, sensors }

    let kind: Kind
    let title: String
    let symbol: String
    let value: String
    let isLit: Bool
}

/// Gom trạng thái thiết bị và kết nối thành đúng những gì màn Giám sát hiển thị.
nonisolated struct MonitorSummary: Equatable, Sendable {
    let state: MonitorState
    let title: String
    let headline: String
    let detail: String
    let symbol: String
    let tone: MonitorTone
    let mode: MonitorMode?
    let reading: MonitorReading
    let lamps: [MonitorLamp]
    let action: MonitorAction
    let needsAcknowledge: Bool
    let showsSimulationLabel: Bool
    /// Cảnh báo liên tục khi người dùng tắt cảm biến, kể cả lúc báo động hay hiệu chuẩn che dòng chính.
    let sensorOffNotice: String?

    init(status: DeviceStatus?, connection: LinkConnection, isSimulated: Bool, lastUpdate: Date?,
         calendar: Calendar = .current) {
        let live = connection == .connected ? status : nil
        let state = Self.state(status: status, connection: connection)
        self.state = state
        (title, headline, detail) = Self.words(state, status: status, connection: connection)
        symbol = Self.symbol(state)
        tone = Self.tone(state)
        mode = live.map(Self.mode)
        reading = Self.reading(state, live: live, status: status, lastUpdate: lastUpdate, calendar: calendar)
        lamps = Self.lamps(live: live, status: status, connection: connection)
        needsAcknowledge = live?.needsAcknowledge ?? false
        showsSimulationLabel = isSimulated
        sensorOffNotice = live.flatMap(Self.sensorOffNotice)
        switch state {
        case .noDevice: action = .connectDevice
        case .linkLost: action = .retry
        default:
            if let live, !live.placeHome { action = .parkSwitch(isOn: live.parked) } else { action = .none }
        }
    }

    private static func sensorOffNotice(_ s: DeviceStatus) -> String? {
        let what: String
        switch (s.gasOn, s.radarOn) {
        case (true, true): return nil
        case (false, false): what = "Cảm biến khí và radar đang tắt"
        case (false, true): what = "Cảm biến khí đang tắt"
        case (true, false): what = "Radar đang tắt"
        }
        return "\(what), sẽ không báo động phần đó. Thiết bị tự bật lại khi khởi động lại."
    }

    private static func isWarming(_ s: DeviceStatus) -> Bool { s.gasOn && (s.warmupSec > 0 || !s.gasValid) }

    private static func state(status: DeviceStatus?, connection: LinkConnection) -> MonitorState {
        switch connection {
        case .disconnected: return status == nil ? .noDevice : .linkLost
        case .connecting: return status == nil ? .connecting : .reconnecting
        case .signalLost: return .signalLost
        case .needsFirmwareUpdate: return .needsFirmwareUpdate
        case .connected: break
        }
        guard let s = status else { return .connecting }
        if s.alarm != .none { return .alarm(s.alarm) }
        if s.gasFault || s.radarSilent { return .sensorFault }
        if s.calibrating { return .calibrating }
        if isWarming(s) { return .warmingUp }
        if !s.gasOn || !s.radarOn { return .sensorOff }
        return .safe
    }

    private static func words(_ state: MonitorState, status: DeviceStatus?,
                              connection: LinkConnection) -> (String, String, String) {
        let warning = status?.sensorWarning ?? ""
        switch state {
        case .noDevice:
            var message = ""
            if case .disconnected(let text) = connection { message = text }
            return ("CHƯA CÓ THIẾT BỊ", "Chưa có thiết bị.", message)
        case .connecting:
            return ("ĐANG NỐI", "Đang nối thiết bị.", "Chờ thiết bị gửi số đo đầu tiên.")
        case .reconnecting:
            return ("ĐANG NỐI LẠI", "Đang nối lại thiết bị.", "Số đang hiện là số cuối, có thể đã cũ.")
        case .linkLost:
            return ("MẤT KẾT NỐI", "Điện thoại không nối được thiết bị.",
                    "Lúc này chưa đọc được khí trong xe, đừng xem là an toàn. "
                        + "Hãy lại gần xe, xem thiết bị còn nguồn không rồi thử lại.")
        case .signalLost:
            return ("MẤT TÍN HIỆU", "Thiết bị ngừng gửi số đo.",
                    "Số đang hiện có thể đã cũ, đừng xem là an toàn. Hãy lại gần xe.")
        case .needsFirmwareUpdate:
            return ("CẦN CẬP NHẬT", "Cần cập nhật firmware.",
                    "Bộ thiết bị đang dùng phiên bản khác với app nên app không đọc số đo của nó. "
                        + "Hãy nạp lại firmware mới nhất cho mạch.")
        case .alarm(let alarm):
            return ((status?.alarmTitle ?? alarm.title).uppercased(), status?.alarmHeadline ?? alarm.title,
                    status?.alarmDetail ?? alarm.advice)
        case .sensorFault:
            return ("CẢM BIẾN LỖI", "Cảm biến cần kiểm tra.", warning)
        case .calibrating:
            return ("HIỆU CHUẨN", "Đang hiệu chuẩn cảm biến khí.", "Giữ thiết bị ở nơi thoáng tới khi xong.")
        case .warmingUp:
            let seconds = Int(status?.warmupSec ?? 0)
            let left = seconds > 0 ? "Còn \(seconds) giây. " : ""
            return ("LÀM NÓNG", "Đang làm nóng cảm biến khí.", "\(left)Lúc này chưa đọc được khí.")
        case .sensorOff:
            let gasOn = status?.gasOn ?? true, radarOn = status?.radarOn ?? true
            let headline = !gasOn && !radarOn ? "Cả hai cảm biến đang tắt."
                : !gasOn ? "Cảm biến khí đang tắt." : "Radar đang tắt."
            return ("CẢM BIẾN TẮT", headline, warning)
        case .safe:
            return ("AN TOÀN", "Chưa thấy nguy cơ.", "Số đo là ước lượng.")
        }
    }

    private static func symbol(_ state: MonitorState) -> String {
        switch state {
        case .noDevice, .linkLost: "antenna.radiowaves.left.and.right.slash"
        case .connecting, .reconnecting: "antenna.radiowaves.left.and.right"
        case .signalLost, .sensorFault: "exclamationmark.triangle"
        case .needsFirmwareUpdate: "arrow.down.circle"
        case .alarm(let alarm): alarm == .person || alarm == .critical ? "figure.child.and.lock" : "aqi.high"
        case .calibrating: "scope"
        case .warmingUp: "flame"
        case .sensorOff: "power"
        case .safe: "checkmark.shield"
        }
    }

    private static func tone(_ state: MonitorState) -> MonitorTone {
        switch state {
        case .safe: .calm
        case .alarm(let alarm): alarm == .gasWarn ? .warning : .danger
        case .linkLost, .signalLost, .sensorFault, .sensorOff: .warning
        default: .muted
        }
    }

    private static func mode(_ s: DeviceStatus) -> MonitorMode {
        if s.placeHome { return .home }
        if !s.parked { return .driving }
        return s.graceSec > 0 ? .waiting(seconds: Int(s.graceSec)) : .watching
    }

    private static func reading(_ state: MonitorState, live: DeviceStatus?, status: DeviceStatus?, lastUpdate: Date?,
                                calendar: Calendar) -> MonitorReading {
        if let s = live {
            if !s.gasOn { return .unavailable("Tắt") }
            if s.gasFault { return .unavailable("Lỗi") }
            if s.calibrating || isWarming(s) { return .unavailable("--") }
            return .live(co: Int(s.coPpm), flammable: Int(s.flammablePpm))
        }
        guard let s = status, s.gasOn, s.gasValid, state != .needsFirmwareUpdate else { return .unavailable("--") }
        var note = "Số cuối"
        if let lastUpdate {
            let time = calendar.dateComponents([.hour, .minute], from: lastUpdate)
            note += String(format: " lúc %d:%02d", time.hour ?? 0, time.minute ?? 0)
        }
        return .stale(co: Int(s.coPpm), flammable: Int(s.flammablePpm), note: note)
    }

    private static func personValue(_ s: DeviceStatus) -> String {
        if !s.radarOn { return "Tắt" }
        if s.radarSilent { return "Lỗi" }
        guard s.present else { return "Không" }
        let cm = Int(s.distanceCm)
        if cm <= 0 { return "Có người" }
        if cm < 100 { return "\(cm) cm" }
        let metres = String(format: "%.1f", (Double(cm) / 10).rounded() / 10)
        return metres.replacingOccurrences(of: ".", with: ",") + " m"
    }

    private static func sensorsValue(_ s: DeviceStatus) -> String {
        if s.gasFault || s.radarSilent { return "Lỗi" }
        if s.calibrating { return "Hiệu chuẩn" }
        if !s.gasOn || !s.radarOn { return "Tắt" }
        if isWarming(s) { return "Làm nóng" }
        return s.needsCalibration ? "Cần hiệu chuẩn" : "Ổn"
    }

    private static func connectionValue(_ connection: LinkConnection, status: DeviceStatus?) -> String {
        switch connection {
        case .connected: "Tốt"
        case .connecting: "Đang nối"
        case .signalLost: "Mất tín hiệu"
        case .disconnected: status == nil ? "Chưa nối" : "Mất"
        case .needsFirmwareUpdate: "Cần cập nhật"
        }
    }

    private static func lamps(live: DeviceStatus?, status: DeviceStatus?, connection: LinkConnection) -> [MonitorLamp] {
        let home = live?.placeHome == true
        let sensors = live.map(sensorsValue) ?? "--"
        return [
            MonitorLamp(kind: .person, title: home ? "Trong phòng" : "Người", symbol: "figure.seated.side",
                        value: live.map(personValue) ?? "--", isLit: live?.present == true && live?.radarOn == true),
            MonitorLamp(kind: .connection, title: "Kết nối", symbol: "antenna.radiowaves.left.and.right",
                        value: connectionValue(connection, status: status), isLit: false),
            MonitorLamp(kind: .parking, title: "Đỗ xe", symbol: "parkingsign",
                        value: home ? "--" : live.map { $0.parked ? "Bật" : "Tắt" } ?? "--",
                        isLit: !home && live?.parked == true),
            MonitorLamp(kind: .sensors, title: "Cảm biến", symbol: "sensor",
                        value: sensors, isLit: sensors != "Ổn" && sensors != "--")
        ]
    }
}
