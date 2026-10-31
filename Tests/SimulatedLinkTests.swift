import XCTest
@testable import App

/// Không test nào chờ thật: thời gian đi bằng `advance(seconds:)` hoặc `sleeper` tiêm vào.
@MainActor
final class SimulatedLinkTests: XCTestCase {
    private func started(_ scenario: SimulatedScenario) -> SimulatedLink {
        let link = SimulatedLink(scenario: scenario, sleeper: nil)
        link.start()
        return link
    }

    private func alarm(_ link: SimulatedLink) -> AlarmType? { link.latestStatus?.alarm }

    /// Mốc giây đầu tiên có mức `target`, tối đa `limit` giây.
    private func secondsUntil(_ target: AlarmType, _ link: SimulatedLink, limit: Int = 120) -> Int? {
        for second in 0...limit {
            if alarm(link) == target { return second }
            link.advance(seconds: 1)
        }
        return nil
    }

    // MARK: - Người bị bỏ quên

    func testForgottenPersonGoesFromParkedThroughGraceToPersonAlarm() {
        let link = started(.forgottenPerson)
        XCTAssertEqual(link.latestStatus?.parked, true)
        XCTAssertEqual(link.latestStatus?.graceSec, 30)
        XCTAssertEqual(alarm(link), AlarmType.none)

        link.advance(seconds: 29)
        XCTAssertEqual(link.latestStatus?.graceSec, 1)
        XCTAssertEqual(alarm(link), AlarmType.none, "còn trong 30 giây chờ thì chưa được báo")

        // Hết 30 giây chờ, thấy người liên tục 5 giây mới báo, như engine firmware
        link.advance(seconds: 5)
        XCTAssertEqual(alarm(link), AlarmType.none)
        link.advance(seconds: 1)
        XCTAssertEqual(alarm(link), .person)
        XCTAssertEqual(link.latestStatus?.personAlarm, true)
        XCTAssertEqual(link.latestStatus?.present, true)
    }

    func testAcknowledgeReturnsForgottenPersonToNormal() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 35)
        XCTAssertEqual(alarm(link), .person)

        try await link.send(.acknowledge)
        let afterAck = try XCTUnwrap(link.latestStatus)
        XCTAssertEqual(afterAck.alarm, AlarmType.none)
        XCTAssertFalse(afterAck.parked)
        XCTAssertFalse(afterAck.personAlarm)

        link.advance(seconds: 60)
        XCTAssertEqual(alarm(link), AlarmType.none, "đã xác nhận thì không báo lại")
        XCTAssertEqual(link.latestStatus?.present, false)
    }

    func testPersonAlarmCannotBeClearedByLeavingParkMode() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 35)
        try await link.send(.setParked(false))
        link.advance(seconds: 1)
        XCTAssertEqual(alarm(link), .person)
        XCTAssertEqual(link.latestStatus?.parked, true)
    }

    func testPersonAlarmIsNeverSilenced() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 35)
        XCTAssertEqual(link.latestStatus?.silenced, false)
    }

    func testLeavingParkModeDuringGraceCancelsWatch() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 10)
        try await link.send(.setParked(false))
        link.advance(seconds: 60)
        XCTAssertEqual(alarm(link), AlarmType.none)
        XCTAssertEqual(link.latestStatus?.graceSec, 0)
    }

    // MARK: - Khí

    func testGasRisingPassesWarnThenDanger() {
        let link = started(.gasRising)
        var seen: [AlarmType] = []
        for _ in 0...60 {
            if let a = alarm(link), seen.last != a { seen.append(a) }
            link.advance(seconds: 1)
        }
        XCTAssertEqual(seen, [.none, .gasWarn, .gasDanger])
    }

    func testGasRisingNeedsThreeSecondConfirmation() {
        let link = started(.gasRising)
        // CO chạm 50 ppm ở giây 8, 200 ppm ở giây 38; mỗi mức cần 3 giây liên tục
        link.advance(seconds: 8)
        XCTAssertEqual(link.latestStatus?.coPpm, 50)
        link.advance(seconds: 2)
        XCTAssertEqual(alarm(link), AlarmType.none)
        link.advance(seconds: 1)
        XCTAssertEqual(alarm(link), .gasWarn)
        XCTAssertEqual(link.latestStatus?.gasLevel, .warn)
        link.advance(seconds: 29)
        XCTAssertEqual(alarm(link), .gasWarn)
        link.advance(seconds: 1)
        XCTAssertEqual(alarm(link), .gasDanger)
        XCTAssertEqual(link.latestStatus?.gasLevel, .danger)
    }

    func testAcknowledgeSilencesGasForFiveMinutesWithoutClearingIt() async throws {
        let link = started(.gasDanger)
        XCTAssertEqual(secondsUntil(.gasDanger, link), 3)
        try await link.send(.acknowledge)
        XCTAssertEqual(alarm(link), .gasDanger)
        XCTAssertEqual(link.latestStatus?.silenced, true)

        link.advance(seconds: 299)
        XCTAssertEqual(link.latestStatus?.silenced, true)
        link.advance(seconds: 1)
        XCTAssertEqual(link.latestStatus?.silenced, false)
    }

    func testTurningGasSensorOffStopsGasAlarm() async throws {
        let link = started(.gasDanger)
        link.advance(seconds: 3)
        try await link.send(.setGasSensor(false))
        XCTAssertEqual(alarm(link), AlarmType.none)
        XCTAssertEqual(link.latestStatus?.gasOn, false)
        XCTAssertEqual(link.latestStatus?.coPpm, 0)

        try await link.send(.setGasSensor(true))
        XCTAssertEqual(secondsUntil(.gasDanger, link), 3, "bật lại phải xác nhận lại 3 giây")
    }

    // MARK: - Các kịch bản còn lại

    func testNormalScenarioStaysSafe() {
        let link = started(.normal)
        link.advance(seconds: 300)
        XCTAssertEqual(alarm(link), AlarmType.none)
        XCTAssertEqual(link.latestStatus?.parked, false)
        XCTAssertEqual(link.latestStatus?.uptimeSec, 300)
    }

    func testCriticalThenAcknowledgeDropsToGasDanger() async throws {
        let link = started(.critical)
        XCTAssertEqual(secondsUntil(.critical, link), 5)
        try await link.send(.acknowledge)
        XCTAssertEqual(alarm(link), .gasDanger)
        XCTAssertEqual(link.latestStatus?.parked, false)
    }

    func testSensorFaultRaisesFlagsAndNoFalseAlarm() async throws {
        let link = started(.sensorFault)
        link.advance(seconds: 40)
        let s = try XCTUnwrap(link.latestStatus)
        XCTAssertTrue(s.gasFault)
        XCTAssertTrue(s.radarSilent)
        XCTAssertFalse(s.gasValid)
        XCTAssertEqual(s.alarm, AlarmType.none)
        XCTAssertNotNil(s.sensorWarning)

        let faults = try await link.readLog().events.filter { $0.kind == .sensorFault }
        XCTAssertEqual(faults.map(\.arg), [0, 1], "mỗi lỗi ghi nhật ký đúng một lần")
    }

    func testDisconnectScenarioStopsFramesAndRejectsCommands() async throws {
        let link = started(.disconnected)
        link.advance(seconds: 4)
        XCTAssertEqual(link.connection, .connected)
        let last = try XCTUnwrap(link.latestStatus)

        link.advance(seconds: 10)
        guard case .disconnected = link.connection else { return XCTFail("phải mất kết nối") }
        XCTAssertEqual(link.latestStatus, last, "mất kết nối thì không có khung mới")

        do {
            try await link.send(.setParked(true))
            XCTFail("không gửi được khi mất kết nối")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
        do {
            _ = try await link.readLog()
            XCTFail("không đọc được khi mất kết nối")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }

    func testAllSevenScenariosFromSpecExist() {
        XCTAssertEqual(SimulatedScenario.allCases.map(\.title), [
            "Bình thường", "Khí tăng dần", "Khí nguy hiểm", "Người bị bỏ quên", "Nguy cấp", "Cảm biến hỏng", "Mất kết nối",
        ])
    }

    func testRunRestartsDeviceWithNewBootId() async throws {
        let link = started(.gasDanger)
        link.advance(seconds: 10)
        let firstBoot = try await link.readLog().bootId

        link.run(.normal)
        XCTAssertEqual(link.scenario, .normal)
        XCTAssertEqual(alarm(link), AlarmType.none)
        XCTAssertEqual(link.latestStatus?.uptimeSec, 0)
        let secondBoot = try await link.readLog().bootId
        XCTAssertNotEqual(firstBoot, secondBoot)
    }

    func testRunAfterDisconnectReconnects() {
        let link = started(.disconnected)
        link.advance(seconds: 6)
        link.run(.normal)
        XCTAssertEqual(link.connection, .connected)
    }

    // MARK: - Lệnh như firmware

    func testRadarOffClearsPersonAlarm() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 35)
        try await link.send(.setRadar(false))
        XCTAssertEqual(alarm(link), AlarmType.none)
        XCTAssertEqual(link.latestStatus?.radarOn, false)
        XCTAssertEqual(link.latestStatus?.distanceCm, -1)
        link.advance(seconds: 60)
        XCTAssertEqual(alarm(link), AlarmType.none)
    }

    func testCalibrationRunsTwoSecondsAndLogsResult() async throws {
        let link = started(.normal)
        try await link.send(.calibrate)
        XCTAssertEqual(link.latestStatus?.calibrating, true)
        link.advance(seconds: 1)
        XCTAssertEqual(link.latestStatus?.calibrating, true)
        link.advance(seconds: 1)
        XCTAssertEqual(link.latestStatus?.calibrating, false)

        let event = try await link.readLog().events.last
        XCTAssertEqual(event?.kind, .calibrated)
        XCTAssertEqual(event?.arg, 1)
        XCTAssertEqual(event?.value, 1034)
    }

    func testCalibrationFailsWhenGasSensorNotUsable() async throws {
        let link = started(.sensorFault)
        link.advance(seconds: 1)
        try await link.send(.calibrate)
        XCTAssertEqual(link.latestStatus?.calibrating, false)
        let event = try await link.readLog().events.last
        XCTAssertEqual(event?.kind, .calibrated)
        XCTAssertEqual(event?.arg, 0)
    }

    func testHomePlaceHasNoParkMode() async throws {
        let link = started(.normal)
        try await link.send(.setPlace(home: true))
        try await link.send(.setParked(true))
        XCTAssertEqual(link.latestStatus?.placeHome, true)
        XCTAssertEqual(link.latestStatus?.parked, false)
    }

    func testPlaceCannotChangeDuringPersonAlarm() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 35)
        try await link.send(.setPlace(home: true))
        XCTAssertEqual(link.latestStatus?.placeHome, false)
        XCTAssertEqual(alarm(link), .person)
    }

    func testAutoParkAndTestOutputsCommands() async throws {
        let link = started(.normal)
        let before = try XCTUnwrap(link.latestStatus)
        XCTAssertTrue(before.autoParkOn)
        try await link.send(.setAutoPark(false))
        XCTAssertEqual(link.latestStatus?.autoParkOn, false)

        let logBefore = try await link.readLog()
        try await link.send(.testOutputs)
        let logAfter = try await link.readLog()
        XCTAssertEqual(logAfter, logBefore, "thử còi không đổi trạng thái")
    }

    // MARK: - Nhật ký và khung

    func testLogRecordsWhatHappenedOldestFirst() async throws {
        let link = started(.forgottenPerson)
        link.advance(seconds: 35)
        try await link.send(.acknowledge)
        let events = try await link.readLog().events
        XCTAssertEqual(events.map(\.kind), [.powerOn, .alarmChanged, .acknowledged, .parkChanged, .alarmChanged])
        XCTAssertEqual(events[1].arg, AlarmType.person.rawValue)
        XCTAssertEqual(events[1].uptimeSec, 35)
        XCTAssertEqual(events[2].arg, 1, "xác nhận từ app")
        XCTAssertEqual(events[2].value, UInt16(AlarmType.person.rawValue))
    }

    func testLogKeepsOnlyNewestSixteen() async throws {
        let link = started(.normal)
        for i in 0..<20 { try await link.send(.setRadar(i % 2 == 1)) }
        let events = try await link.readLog().events
        XCTAssertEqual(events.count, 16)
        XCTAssertTrue(events.allSatisfy { $0.kind == .sensorToggled })
    }

    func testSeqIncreasesAndWraps() {
        let link = started(.normal)
        XCTAssertEqual(link.latestStatus?.seq, 0)
        link.advance(seconds: 1)
        XCTAssertEqual(link.latestStatus?.seq, 1)
        link.advance(seconds: 255)
        XCTAssertEqual(link.latestStatus?.seq, 0)
    }

    // MARK: - Luồng và đồng hồ tiêm

    func testCommandBeforeStartIsRejected() async {
        let link = SimulatedLink(scenario: .normal, sleeper: nil)
        XCTAssertEqual(link.connection, .connecting)
        do {
            try await link.send(.calibrate)
            XCTFail("chưa kết nối thì không gửi được")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }

    func testStatusStreamDeliversCurrentThenNewFramesToEveryListener() async {
        let link = started(.normal)
        let a = link.statusUpdates()
        let b = link.statusUpdates()
        link.advance(seconds: 2)
        let framesA = await a.first(3)
        let framesB = await b.first(3)
        XCTAssertEqual(framesA.map(\.uptimeSec), [0, 1, 2])
        XCTAssertEqual(framesB.map(\.uptimeSec), [0, 1, 2])
    }

    func testConnectionStreamReportsLoss() async {
        let link = started(.disconnected)
        let stream = link.connectionUpdates()
        link.advance(seconds: 5)
        let states = await stream.first(2)
        XCTAssertEqual(states.first, .connected)
        guard case .disconnected? = states.last else { return XCTFail("phải báo mất kết nối") }
    }

    func testInjectedSleeperDrivesClockWithoutRealWaiting() async {
        let remaining = Countdown(36)
        let link = SimulatedLink(scenario: .forgottenPerson) { _ in
            if await remaining.next() == 0 { throw CancellationError() }
        }
        let frames = link.statusUpdates()
        link.start()
        for await frame in frames where frame.alarm == .person {
            XCTAssertEqual(frame.uptimeSec, 35)
            break
        }
    }

    func testStopEndsTickingAndCommands() async {
        let link = started(.normal)
        link.stop()
        guard case .disconnected = link.connection else { return XCTFail("phải dừng kết nối") }
        link.advance(seconds: 5)
        XCTAssertEqual(link.latestStatus?.uptimeSec, 0)
    }

    // MARK: - Chọn bản liên kết

    func testMockDeviceArgumentSelectsSimulation() {
        XCTAssertTrue(DeviceLinkFactory.make(arguments: ["App", "-mockDevice"], environment: [:]).isSimulated)
        XCTAssertTrue(DeviceLinkFactory.make(arguments: ["App"], environment: ["MOCK_DEVICE": "1"]).isSimulated)
    }

    func testWithoutMockDeviceNoSimulationIsShownAsRealData() async {
        let link = DeviceLinkFactory.make(arguments: ["App"], environment: [:])
        XCTAssertFalse(link.isSimulated)
        XCTAssertNil(link.latestStatus)
        do {
            try await link.send(.acknowledge)
            XCTFail("không có thiết bị thì không gửi được")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }
}

private actor Countdown {
    private var left: Int
    init(_ left: Int) { self.left = left }
    func next() -> Int {
        left -= 1
        return left
    }
}

private extension AsyncStream {
    func first(_ count: Int) async -> [Element] {
        var out: [Element] = []
        for await value in self {
            out.append(value)
            if out.count == count { break }
        }
        return out
    }
}
