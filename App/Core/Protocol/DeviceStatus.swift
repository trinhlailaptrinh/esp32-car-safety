import Foundation

/// Khung trạng thái 24 byte của ESP32, tên trường theo docs/GIAO_THUC_BLE.md.
nonisolated struct DeviceStatus: Equatable, Sendable {
    var version: UInt8
    var seq: UInt8
    var alarm: AlarmType
    var gasLevel: GasLevel

    // flagsA
    var parked: Bool
    var silenced: Bool
    var gasValid: Bool
    var present: Bool
    var gasOn: Bool
    var radarOn: Bool
    var gasFault: Bool
    var radarSilent: Bool

    // flagsB
    var placeHome: Bool
    var autoParkOn: Bool
    var needsCalibration: Bool
    var personAlarm: Bool
    var autoParked: Bool
    var calibrating: Bool

    var coPpm: UInt16
    var flammablePpm: UInt16
    /// −1 là không có.
    var distanceCm: Int16
    var ratioX100: UInt16
    var warmupSec: UInt16
    var graceSec: UInt16
    var voltMv: UInt16
    var uptimeSec: UInt32

    var ratio: Double { Double(ratioX100) / 100 }
    var volt: Double { Double(voltMv) / 1000 }

    /// Đã tắt tiếng thì không còn gì để xác nhận, màn chính không được giống màn báo động.
    var needsAcknowledge: Bool { alarm != .none && !silenced }
    var playbook: AlarmPlaybook? { AlarmPlaybook.make(alarm, atHome: placeHome) }
    var alarmTitle: String { playbook?.title ?? alarm.title }
    var alarmHeadline: String { silenced ? "\(alarmTitle) (đã tắt tiếng)" : alarmTitle }
    var alarmDetail: String {
        let advice = playbook?.summary ?? alarm.advice
        return silenced ? "Còi đã tắt. \(advice)" : advice
    }

    /// Câu cảnh báo khi một cảm biến không canh được. Lỗi nói trước vì người dùng không tự gây ra.
    var sensorWarning: String? {
        if gasFault && radarSilent { return "Cảm biến khí và radar đang lỗi, xe không được canh. Hãy kiểm tra dây nối." }
        if gasFault { return "Cảm biến khí đang lỗi, không đo được khí độc. Hãy kiểm tra dây nối." }
        if radarSilent { return "Radar không gửi dữ liệu, không phát hiện được người. Hãy kiểm tra dây nối." }
        if !gasOn || !radarOn { return "Cảm biến đang tắt sẽ không báo động. Nhớ bật lại khi dùng xe." }
        return nil
    }

    /// Trả `nil` khi phải bỏ khung: ngắn hơn 24 byte, hoặc mức báo động, mức khí ngoài bảng giao thức.
    /// Khung dài hơn chỉ đọc 24 byte đầu.
    static func decode(_ data: Data) -> DecodedFrame<DeviceStatus>? {
        guard data.count >= ProtocolV1.statusFrameSize else { return nil }
        var r = ByteReader(Array(data))
        let version = r.u8()
        guard version == ProtocolV1.version else { return .needsFirmwareUpdate(version: version) }
        let seq = r.u8()
        guard let alarm = AlarmType(rawValue: r.u8()), let gasLevel = GasLevel(rawValue: r.u8()) else { return nil }
        let a = r.u8()
        let b = r.u8()
        return .frame(DeviceStatus(
            version: version, seq: seq, alarm: alarm, gasLevel: gasLevel,
            parked: a & 1 << 0 != 0, silenced: a & 1 << 1 != 0, gasValid: a & 1 << 2 != 0, present: a & 1 << 3 != 0,
            gasOn: a & 1 << 4 != 0, radarOn: a & 1 << 5 != 0, gasFault: a & 1 << 6 != 0, radarSilent: a & 1 << 7 != 0,
            placeHome: b & 1 << 0 != 0, autoParkOn: b & 1 << 1 != 0, needsCalibration: b & 1 << 2 != 0,
            personAlarm: b & 1 << 3 != 0, autoParked: b & 1 << 4 != 0, calibrating: b & 1 << 5 != 0,
            coPpm: r.u16(), flammablePpm: r.u16(), distanceCm: r.i16(), ratioX100: r.u16(),
            warmupSec: r.u16(), graceSec: r.u16(), voltMv: r.u16(), uptimeSec: r.u32()))
    }
}
