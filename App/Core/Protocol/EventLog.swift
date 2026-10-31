import Foundation

/// Loại sự kiện trong nhật ký của mạch.
nonisolated enum LogEventType: UInt8, Sendable {
    case alarmChanged = 1
    case parkChanged = 2
    case autoParked = 3
    case acknowledged = 4
    case calibrated = 5
    case sensorToggled = 6
    case powerOn = 7
    case sensorFault = 8
}

nonisolated struct LogEvent: Equatable, Sendable {
    var uptimeSec: UInt32
    var type: UInt8
    var arg: UInt8
    var value: UInt16

    /// `nil` với loại app chưa biết: giữ nguyên số gốc, không đoán nghĩa.
    var kind: LogEventType? { LogEventType(rawValue: type) }
}

/// Khung nhật ký: sự kiện cũ trước mới sau.
nonisolated struct EventLog: Equatable, Sendable {
    var version: UInt8
    var bootId: UInt16
    var events: [LogEvent]

    /// Trả `nil` khi khung thiếu byte so với `count` khai trong đầu khung.
    static func decode(_ data: Data) -> DecodedFrame<EventLog>? {
        guard data.count >= ProtocolV1.logHeaderSize else { return nil }
        var r = ByteReader(Array(data))
        let version = r.u8()
        guard version == ProtocolV1.version else { return .needsFirmwareUpdate(version: version) }
        let count = Int(r.u8())
        let bootId = r.u16()
        guard data.count >= ProtocolV1.logHeaderSize + count * ProtocolV1.logEntrySize else { return nil }
        let events = (0..<count).map { _ in
            LogEvent(uptimeSec: r.u32(), type: r.u8(), arg: r.u8(), value: r.u16())
        }
        return .frame(EventLog(version: version, bootId: bootId, events: events))
    }
}
