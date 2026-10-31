import XCTest
@testable import App

/// Đối chiếu bộ giải mã Swift với `Tests/Fixtures/golden.txt`, bản chép nguyên văn của protocol/golden.txt.
final class ProtocolTests: XCTestCase {
    private struct GoldenRecord {
        var kind: String
        var hex: String
        var expected: [String: String]
        var line: UInt
    }

    private func fixtureText() throws -> String {
        let bundle = Bundle(for: ProtocolTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "golden", withExtension: "txt"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func goldenRecords() throws -> [GoldenRecord] {
        var records: [GoldenRecord] = []
        for (index, line) in try fixtureText().components(separatedBy: "\n").enumerated() {
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let parts = line.components(separatedBy: " ")
            var fields: [String: String] = [:]
            for part in parts.dropFirst() {
                let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                XCTAssertEqual(pair.count, 2, "dòng \(index + 1): \(part)")
                fields[String(pair[0])] = String(pair[1])
            }
            let hex = try XCTUnwrap(fields.removeValue(forKey: "hex"))
            records.append(GoldenRecord(kind: parts[0], hex: hex, expected: fields, line: UInt(index + 1)))
        }
        return records
    }

    private func data(hex: String) throws -> Data {
        XCTAssertEqual(hex.count % 2, 0)
        var out = Data()
        var rest = Substring(hex)
        while !rest.isEmpty {
            out.append(try XCTUnwrap(UInt8(rest.prefix(2), radix: 16)))
            rest = rest.dropFirst(2)
        }
        return out
    }

    /// Mọi trường của khung, cùng khoá với golden: thiếu hay thừa trường đều lệch.
    private func fields(of s: DeviceStatus) -> [String: String] {
        let flags: [String: Bool] = [
            "parked": s.parked, "silenced": s.silenced, "gasValid": s.gasValid, "present": s.present,
            "gasOn": s.gasOn, "radarOn": s.radarOn, "gasFault": s.gasFault, "radarSilent": s.radarSilent,
            "placeHome": s.placeHome, "autoParkOn": s.autoParkOn, "needsCalibration": s.needsCalibration,
            "personAlarm": s.personAlarm, "autoParked": s.autoParked, "calibrating": s.calibrating,
        ]
        var out = flags.mapValues { $0 ? "1" : "0" }
        out["version"] = "\(s.version)"
        out["seq"] = "\(s.seq)"
        out["alarm"] = "\(s.alarm.rawValue)"
        out["gasLevel"] = "\(s.gasLevel.rawValue)"
        out["coPpm"] = "\(s.coPpm)"
        out["flammablePpm"] = "\(s.flammablePpm)"
        out["distanceCm"] = "\(s.distanceCm)"
        out["ratioX100"] = "\(s.ratioX100)"
        out["warmupSec"] = "\(s.warmupSec)"
        out["graceSec"] = "\(s.graceSec)"
        out["voltMv"] = "\(s.voltMv)"
        out["uptimeSec"] = "\(s.uptimeSec)"
        return out
    }

    private func fields(of log: EventLog) -> [String: String] {
        [
            "version": "\(log.version)",
            "count": "\(log.events.count)",
            "bootId": "\(log.bootId)",
            "events": log.events.map { "\($0.uptimeSec):\($0.type):\($0.arg):\($0.value)" }.joined(separator: ","),
        ]
    }

    private func validFrame() throws -> Data {
        try data(hex: "0101000034020c005700ffff000200000000e00208070000")
    }

    // MARK: - Golden

    func testFixtureIsVerbatimCopyOfProtocolGolden() throws {
        let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let original = try String(contentsOf: repoRoot.appending(path: "protocol/golden.txt"), encoding: .utf8)
        XCTAssertEqual(try fixtureText(), original)
    }

    func testEveryGoldenStatusLineDecodesFieldByField() throws {
        let records = try goldenRecords().filter { $0.kind == "status" }
        XCTAssertEqual(records.count, 23)
        for record in records {
            guard case .frame(let status)? = DeviceStatus.decode(try data(hex: record.hex)) else {
                XCTFail("dòng \(record.line) không giải mã được", line: record.line)
                continue
            }
            XCTAssertEqual(fields(of: status), record.expected, "dòng \(record.line)")
        }
    }

    func testEveryGoldenLogLineDecodesFieldByField() throws {
        let records = try goldenRecords().filter { $0.kind == "log" }
        XCTAssertEqual(records.count, 3)
        for record in records {
            guard case .frame(let log)? = EventLog.decode(try data(hex: record.hex)) else {
                XCTFail("dòng \(record.line) không giải mã được", line: record.line)
                continue
            }
            XCTAssertEqual(fields(of: log), record.expected, "dòng \(record.line)")
        }
    }

    func testGoldenHasNoUnknownRecordKind() throws {
        XCTAssertEqual(Set(try goldenRecords().map(\.kind)), ["status", "log"])
    }

    // MARK: - Khung trạng thái

    func testShortFramesAreDropped() throws {
        let full = try validFrame()
        XCTAssertNil(DeviceStatus.decode(Data()))
        XCTAssertNil(DeviceStatus.decode(full.prefix(1)))
        XCTAssertNil(DeviceStatus.decode(full.prefix(23)))
    }

    func testShortFrameOfOtherVersionIsDroppedNotReported() throws {
        var frame = try validFrame().prefix(23)
        frame[frame.startIndex] = 2
        XCTAssertNil(DeviceStatus.decode(frame))
    }

    func testOtherVersionReportsFirmwareUpdateWithoutGuessing() throws {
        for version: UInt8 in [0, 2, 255] {
            var frame = try validFrame()
            frame[0] = version
            XCTAssertEqual(DeviceStatus.decode(frame), .needsFirmwareUpdate(version: version))
        }
    }

    func testLongerFrameReadsFirst24Bytes() throws {
        let frame = try validFrame()
        XCTAssertEqual(DeviceStatus.decode(frame + Data(repeating: 0xEE, count: 40)), DeviceStatus.decode(frame))
    }

    func testDecodeWorksOnDataSlice() throws {
        let frame = try validFrame()
        let slice = (Data([9, 9, 9]) + frame).dropFirst(3)
        XCTAssertNotEqual(slice.startIndex, 0)
        XCTAssertEqual(DeviceStatus.decode(slice), DeviceStatus.decode(frame))
    }

    func testAlarmOrGasLevelOutsideTableDropsFrame() throws {
        var badAlarm = try validFrame()
        badAlarm[2] = 5
        XCTAssertNil(DeviceStatus.decode(badAlarm))
        var badGas = try validFrame()
        badGas[3] = 3
        XCTAssertNil(DeviceStatus.decode(badGas))
    }

    func testAlarmKeepsExistingVietnameseTexts() {
        XCTAssertEqual(AlarmType.person.title, "CÓ NGƯỜI BỊ BỎ QUÊN TRÊN XE")
        XCTAssertEqual(AlarmType.critical.advice, "Mở cửa xe NGAY, đưa người ra ngoài nơi thoáng khí. Gọi 115 nếu cần.")
    }

    func testSensorWarningPrefersFaultOverSwitchedOff() throws {
        guard case .frame(var s)? = DeviceStatus.decode(try validFrame()) else { return XCTFail("khung mẫu hỏng") }
        XCTAssertNil(s.sensorWarning)
        s.gasOn = false
        XCTAssertEqual(s.sensorWarning, "Cảm biến đang tắt sẽ không báo động. Nhớ bật lại khi dùng xe.")
        s.radarSilent = true
        XCTAssertEqual(s.sensorWarning, "Radar không gửi dữ liệu, không phát hiện được người. Hãy kiểm tra dây nối.")
        s.gasFault = true
        XCTAssertEqual(s.sensorWarning, "Cảm biến khí và radar đang lỗi, xe không được canh. Hãy kiểm tra dây nối.")
    }

    // MARK: - Nhật ký

    func testLogShorterThanHeaderIsDropped() {
        XCTAssertNil(EventLog.decode(Data()))
        XCTAssertNil(EventLog.decode(Data([1, 0, 0])))
    }

    func testLogMissingEntryBytesIsDropped() throws {
        let frame = try data(hex: "010134120100000007000000")
        XCTAssertNotNil(EventLog.decode(frame))
        XCTAssertNil(EventLog.decode(frame.dropLast()))
    }

    func testLogOtherVersionReportsFirmwareUpdate() {
        XCTAssertEqual(EventLog.decode(Data([2, 0, 0, 0])), .needsFirmwareUpdate(version: 2))
    }

    func testLogUnknownEventTypeKeepsRawValue() throws {
        let frame = try data(hex: "0101341201000000630500ff")
        guard case .frame(let log)? = EventLog.decode(frame) else { return XCTFail("không giải mã được") }
        XCTAssertEqual(log.events.first?.type, 99)
        XCTAssertNil(log.events.first?.kind)
    }

    func testLogKnownEventKind() throws {
        let frame = try data(hex: "010134120100000007000000")
        guard case .frame(let log)? = EventLog.decode(frame) else { return XCTFail("không giải mã được") }
        XCTAssertEqual(log.events.first?.kind, .powerOn)
    }

    // MARK: - Lệnh

    func testCommandPayloadsFollowProtocolTable() {
        let table: [(DeviceCommand, [UInt8])] = [
            (.setParked(false), [1, 0]), (.setParked(true), [1, 1]),
            (.acknowledge, [2, 0]),
            (.setGasSensor(false), [3, 0]), (.setGasSensor(true), [3, 1]),
            (.setRadar(false), [4, 0]), (.setRadar(true), [4, 1]),
            (.calibrate, [5, 0]),
            (.setPlace(home: false), [6, 0]), (.setPlace(home: true), [6, 1]),
            (.setAutoPark(false), [7, 0]), (.setAutoPark(true), [7, 1]),
            (.testOutputs, [8, 0]),
        ]
        for (command, bytes) in table {
            XCTAssertEqual(Array(command.payload), bytes, "\(command)")
        }
    }
}
