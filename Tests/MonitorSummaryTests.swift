import XCTest
@testable import App

/// Mỗi trạng thái phải cho đúng chữ: người dùng đọc tiêu đề và mô tả, không đoán qua màu.
final class MonitorSummaryTests: XCTestCase {
    private func summary(_ status: DeviceStatus? = .sample(), connection: LinkConnection = .connected,
                         simulated: Bool = false, lastUpdate: Date? = nil) -> MonitorSummary {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return MonitorSummary(status: status, connection: connection, isSimulated: simulated,
                              lastUpdate: lastUpdate, calendar: calendar)
    }

    private func status(_ change: (inout DeviceStatus) -> Void) -> DeviceStatus {
        var s = DeviceStatus.sample()
        change(&s)
        return s
    }

    private func lamp(_ s: MonitorSummary, _ kind: MonitorLamp.Kind) -> MonitorLamp? {
        s.lamps.first { $0.kind == kind }
    }

    // MARK: - Kết nối

    func testNoDevice() {
        let s = summary(nil, connection: .disconnected("Chưa nối thiết bị nào."))
        XCTAssertEqual(s.state, .noDevice)
        XCTAssertEqual(s.title, "CHƯA CÓ THIẾT BỊ")
        XCTAssertEqual(s.headline, "Chưa có thiết bị.")
        XCTAssertEqual(s.detail, "Chưa nối thiết bị nào.")
        XCTAssertEqual(s.action, .connectDevice)
        XCTAssertEqual(s.reading, .unavailable("--"))
        XCTAssertEqual(lamp(s, .connection)?.value, "Chưa nối")
        XCTAssertEqual(lamp(s, .person)?.value, "--")
    }

    func testConnectingForTheFirstTimeHasNoNumbersYet() {
        let s = summary(nil, connection: .connecting)
        XCTAssertEqual(s.state, .connecting)
        XCTAssertEqual(s.title, "ĐANG NỐI")
        XCTAssertEqual(s.reading, .unavailable("--"))
        XCTAssertEqual(s.action, .none)
    }

    func testConnectedButFirstFrameNotArrivedIsStillConnecting() {
        XCTAssertEqual(summary(nil, connection: .connected).state, .connecting)
    }

    func testReconnectingKeepsLastNumbersAsStale() {
        let s = summary(status { $0.coPpm = 12; $0.flammablePpm = 180 }, connection: .connecting,
                        lastUpdate: Date(timeIntervalSince1970: 9 * 3600 + 38 * 60))
        XCTAssertEqual(s.state, .reconnecting)
        XCTAssertEqual(s.title, "ĐANG NỐI LẠI")
        XCTAssertEqual(s.headline, "Đang nối lại thiết bị.")
        XCTAssertEqual(s.detail, "Số đang hiện là số cuối, có thể đã cũ.")
        XCTAssertEqual(s.reading, .stale(co: 12, flammable: 180, note: "Số cuối lúc 9:38"))
        XCTAssertEqual(lamp(s, .connection)?.value, "Đang nối")
    }

    func testLinkLostWarnsNotToAssumeSafeAndOffersRetry() {
        let s = summary(status { $0.coPpm = 12; $0.flammablePpm = 180 }, connection: .disconnected("Mất kết nối."),
                        lastUpdate: Date(timeIntervalSince1970: 21 * 3600 + 5 * 60))
        XCTAssertEqual(s.state, .linkLost)
        XCTAssertEqual(s.title, "MẤT KẾT NỐI")
        XCTAssertEqual(s.headline, "Điện thoại không nối được thiết bị.")
        XCTAssertEqual(s.detail, "Lúc này chưa đọc được khí trong xe, đừng xem là an toàn. "
                       + "Hãy lại gần xe, xem thiết bị còn nguồn không rồi thử lại.")
        XCTAssertEqual(s.action, .retry)
        XCTAssertEqual(s.reading, .stale(co: 12, flammable: 180, note: "Số cuối lúc 21:05"))
        XCTAssertEqual(lamp(s, .connection)?.value, "Mất")
        XCTAssertEqual(lamp(s, .sensors)?.value, "--")
        XCTAssertEqual(lamp(s, .person)?.value, "--")
    }

    func testSignalLost() {
        let s = summary(connection: .signalLost, lastUpdate: nil)
        XCTAssertEqual(s.state, .signalLost)
        XCTAssertEqual(s.title, "MẤT TÍN HIỆU")
        XCTAssertEqual(s.headline, "Thiết bị ngừng gửi số đo.")
        XCTAssertEqual(s.detail, "Số đang hiện có thể đã cũ, đừng xem là an toàn. Hãy lại gần xe.")
        XCTAssertEqual(s.reading, .stale(co: 0, flammable: 0, note: "Số cuối"))
        XCTAssertEqual(lamp(s, .connection)?.value, "Mất tín hiệu")
    }

    func testNeedsFirmwareUpdate() {
        let s = summary(nil, connection: .needsFirmwareUpdate)
        XCTAssertEqual(s.state, .needsFirmwareUpdate)
        XCTAssertEqual(s.title, "CẦN CẬP NHẬT")
        XCTAssertEqual(s.headline, "Cần cập nhật firmware.")
        XCTAssertEqual(s.action, .none)
    }

    // MARK: - Thiết bị đang nối

    func testSafeWithLiveNumbers() {
        let s = summary(status { $0.coPpm = 9; $0.flammablePpm = 64 })
        XCTAssertEqual(s.state, .safe)
        XCTAssertEqual(s.title, "AN TOÀN")
        XCTAssertEqual(s.headline, "Chưa thấy nguy cơ.")
        XCTAssertEqual(s.detail, "Số đo là ước lượng.")
        XCTAssertEqual(s.reading, .live(co: 9, flammable: 64))
        XCTAssertEqual(s.tone, .calm)
    }

    func testWarmingUp() {
        let s = summary(status { $0.warmupSec = 120; $0.gasValid = false })
        XCTAssertEqual(s.state, .warmingUp)
        XCTAssertEqual(s.title, "LÀM NÓNG")
        XCTAssertEqual(s.headline, "Đang làm nóng cảm biến khí.")
        XCTAssertEqual(s.detail, "Còn 120 giây. Lúc này chưa đọc được khí.")
        XCTAssertEqual(s.reading, .unavailable("--"))
        XCTAssertEqual(lamp(s, .sensors)?.value, "Làm nóng")
    }

    func testInvalidGasWithoutCountdownStillCountsAsWarmingUp() {
        let s = summary(status { $0.gasValid = false })
        XCTAssertEqual(s.state, .warmingUp)
        XCTAssertEqual(s.detail, "Lúc này chưa đọc được khí.")
    }

    func testCalibrating() {
        let s = summary(status { $0.calibrating = true })
        XCTAssertEqual(s.state, .calibrating)
        XCTAssertEqual(s.title, "HIỆU CHUẨN")
        XCTAssertEqual(s.headline, "Đang hiệu chuẩn cảm biến khí.")
        XCTAssertEqual(s.detail, "Giữ thiết bị ở nơi thoáng tới khi xong.")
        XCTAssertEqual(s.reading, .unavailable("--"))
        XCTAssertEqual(lamp(s, .sensors)?.value, "Hiệu chuẩn")
    }

    func testGasSensorFault() {
        let s = summary(status { $0.gasFault = true })
        XCTAssertEqual(s.state, .sensorFault)
        XCTAssertEqual(s.title, "CẢM BIẾN LỖI")
        XCTAssertEqual(s.detail, "Cảm biến khí đang lỗi, không đo được khí độc. Hãy kiểm tra dây nối.")
        XCTAssertEqual(s.reading, .unavailable("Lỗi"))
        XCTAssertEqual(lamp(s, .sensors)?.value, "Lỗi")
    }

    func testRadarFaultKeepsGasNumbers() {
        let s = summary(status { $0.radarSilent = true; $0.coPpm = 7 })
        XCTAssertEqual(s.state, .sensorFault)
        XCTAssertEqual(s.detail, "Radar không gửi dữ liệu, không phát hiện được người. Hãy kiểm tra dây nối.")
        XCTAssertEqual(s.reading, .live(co: 7, flammable: 0))
        XCTAssertEqual(lamp(s, .person)?.value, "Lỗi")
    }

    func testGasSensorOff() {
        let s = summary(status { $0.gasOn = false; $0.gasValid = false })
        XCTAssertEqual(s.state, .sensorOff)
        XCTAssertEqual(s.title, "CẢM BIẾN TẮT")
        XCTAssertEqual(s.headline, "Cảm biến khí đang tắt.")
        XCTAssertEqual(s.detail, "Cảm biến đang tắt sẽ không báo động. Nhớ bật lại khi dùng xe.")
        XCTAssertEqual(s.reading, .unavailable("Tắt"))
        XCTAssertEqual(lamp(s, .sensors)?.value, "Tắt")
    }

    func testRadarOff() {
        let s = summary(status { $0.radarOn = false })
        XCTAssertEqual(s.state, .sensorOff)
        XCTAssertEqual(s.headline, "Radar đang tắt.")
        XCTAssertEqual(lamp(s, .person)?.value, "Tắt")
    }

    func testBothSensorsOff() {
        let s = summary(status { $0.radarOn = false; $0.gasOn = false })
        XCTAssertEqual(s.headline, "Cả hai cảm biến đang tắt.")
    }

    func testNeedsCalibrationShowsOnSensorLampOnly() {
        let s = summary(status { $0.needsCalibration = true })
        XCTAssertEqual(s.state, .safe)
        XCTAssertEqual(lamp(s, .sensors)?.value, "Cần hiệu chuẩn")
    }

    func testAlarmWinsOverEverySensorState() {
        let s = summary(status { $0.alarm = .gasDanger; $0.coPpm = 240; $0.radarOn = false })
        XCTAssertEqual(s.state, .alarm(.gasDanger))
        XCTAssertEqual(s.title, "KHÍ ĐỘC NGUY HIỂM")
        XCTAssertEqual(s.detail, AlarmType.gasDanger.advice)
        XCTAssertEqual(s.tone, .danger)
        XCTAssertTrue(s.needsAcknowledge)
    }

    func testGasWarnIsWarningTone() {
        let s = summary(status { $0.alarm = .gasWarn })
        XCTAssertEqual(s.title, "CẢNH BÁO KHÍ ĐỘC")
        XCTAssertEqual(s.tone, .warning)
    }

    func testSilencedAlarmDoesNotAskForAcknowledgeAgain() {
        let s = summary(.sample(alarm: .gasWarn, silenced: true))
        XCTAssertEqual(s.headline, "Cảnh báo khí độc (đã tắt tiếng)")
        XCTAssertEqual(s.detail, "Còi đã tắt. \(AlarmType.gasWarn.advice)")
        XCTAssertFalse(s.needsAcknowledge)
    }

    func testFaultWinsOverCalibratingAndOff() {
        XCTAssertEqual(summary(status { $0.gasFault = true; $0.calibrating = true; $0.radarOn = false }).state,
                       .sensorFault)
    }

    // MARK: - Chế độ

    func testDriving() {
        let s = summary(status { $0.parked = false })
        XCTAssertEqual(s.mode, .driving)
        XCTAssertEqual(s.mode?.title, "Đang lái")
        XCTAssertNil(s.mode?.countdownSec)
        XCTAssertEqual(s.action, .parkSwitch(isOn: false))
        XCTAssertEqual(lamp(s, .parking)?.value, "Tắt")
    }

    func testGraceCountdown() {
        let s = summary(status { $0.graceSec = 18 })
        XCTAssertEqual(s.mode, .waiting(seconds: 18))
        XCTAssertEqual(s.mode?.title, "Đang chờ")
        XCTAssertEqual(s.mode?.countdownSec, 18)
        XCTAssertEqual(s.action, .parkSwitch(isOn: true))
    }

    func testWatching() {
        let s = summary()
        XCTAssertEqual(s.mode, .watching)
        XCTAssertEqual(s.mode?.title, "Đang canh")
        XCTAssertEqual(lamp(s, .parking)?.value, "Bật")
        XCTAssertEqual(lamp(s, .parking)?.isLit, true)
    }

    func testHomeHasNoParkingSwitch() {
        let s = summary(.sample(placeHome: true))
        XCTAssertEqual(s.mode, .home)
        XCTAssertEqual(s.mode?.title, "Trong nhà")
        XCTAssertEqual(s.action, .none)
        XCTAssertEqual(lamp(s, .parking)?.value, "--")
    }

    func testNoModeWhenNumbersCannotBeTrusted() {
        XCTAssertNil(summary(connection: .signalLost).mode)
        XCTAssertNil(summary(connection: .disconnected("x")).mode)
    }

    // MARK: - Đèn và nhãn

    func testPersonLampValues() {
        XCTAssertEqual(lamp(summary(.sample(present: false)), .person)?.value, "Không")
        XCTAssertEqual(lamp(summary(.sample(present: true)), .person)?.value, "Có người")
        XCTAssertEqual(lamp(summary(status { $0.present = true; $0.distanceCm = 85 }), .person)?.value, "85 cm")
        XCTAssertEqual(lamp(summary(status { $0.present = true; $0.distanceCm = 120 }), .person)?.value, "1,2 m")
        XCTAssertEqual(lamp(summary(status { $0.present = true; $0.distanceCm = 100 }), .person)?.isLit, true)
    }

    func testAllFourLampsAlwaysPresentWithSymbolAndText() {
        for s in [summary(), summary(nil, connection: .disconnected("x")), summary(connection: .signalLost)] {
            XCTAssertEqual(s.lamps.map(\.kind), [.person, .connection, .parking, .sensors])
            XCTAssertTrue(s.lamps.allSatisfy { !$0.symbol.isEmpty && !$0.value.isEmpty && !$0.title.isEmpty })
        }
    }

    func testEveryStateHasShapeAndWords() {
        let all = [summary(), summary(nil, connection: .disconnected("x")), summary(connection: .signalLost),
                   summary(status { $0.gasFault = true }), summary(status { $0.alarm = .critical })]
        for s in all {
            XCTAssertFalse(s.symbol.isEmpty)
            XCTAssertFalse(s.title.isEmpty)
            XCTAssertFalse(s.detail.isEmpty)
        }
    }

    func testSimulatedLabelFollowsTheLink() {
        XCTAssertTrue(summary(simulated: true).showsSimulationLabel)
        XCTAssertFalse(summary(simulated: false).showsSimulationLabel)
    }
}
