import XCTest
@testable import App

@MainActor
final class CalibrationFlowTests: XCTestCase {
    private func ready() -> DeviceStatus { .sample() }

    private func warming(secondsLeft: UInt16) -> DeviceStatus {
        var s = DeviceStatus.sample()
        s.warmupSec = secondsLeft
        s.gasValid = false
        return s
    }

    private func calibrated(_ ok: Bool, r0X100: UInt16 = 1034, at sec: UInt32 = 10) -> LogEvent {
        LogEvent(uptimeSec: sec, type: LogEventType.calibrated.rawValue, arg: ok ? 1 : 0, value: r0X100)
    }

    private func log(boot: UInt16 = 7, _ events: [LogEvent] = []) -> EventLog {
        EventLog(version: ProtocolV1.version, bootId: boot, events: events)
    }

    /// Đã qua bước nơi thoáng và đã gửi lệnh lúc t = 100.
    private func running(baseline: EventLog? = nil) -> CalibrationFlow {
        var flow = CalibrationFlow()
        flow.confirmVentilated()
        XCTAssertTrue(flow.begin(status: ready(), connected: true, log: baseline ?? log(), now: 100))
        return flow
    }

    private func calibratingOff(_ flow: inout CalibrationFlow, now: Double) {
        var s = ready()
        s.calibrating = false
        flow.update(status: s, now: now)
    }

    // MARK: - Chặn khi chưa sẵn sàng

    func testStartsByAskingForFreshAirBeforeAnything() {
        var flow = CalibrationFlow()
        XCTAssertEqual(flow.step, .ventilate)
        XCTAssertFalse(flow.begin(status: ready(), connected: true, log: log(), now: 0),
                       "Chưa xác nhận đã ra nơi thoáng thì không được đo")
        flow.confirmVentilated()
        XCTAssertEqual(flow.step, .warmupCheck)
    }

    func testNotWarmedUpBlocksRunAndTellsTimeLeft() {
        var flow = CalibrationFlow()
        flow.confirmVentilated()
        let status = warming(secondsLeft: 120)
        XCTAssertEqual(CalibrationFlow.blocker(for: status, connected: true), .warmingUp(secondsLeft: 120))
        XCTAssertFalse(flow.begin(status: status, connected: true, log: log(), now: 0))
        XCTAssertEqual(flow.step, .warmupCheck, "Vẫn ở bước làm nóng, chưa gửi lệnh")
    }

    func testGasValidFalseAloneStillCountsAsWarming() {
        var s = ready()
        s.gasValid = false
        XCTAssertEqual(CalibrationFlow.blocker(for: s, connected: true), .warmingUp(secondsLeft: 0))
    }

    func testOtherBlockers() {
        var off = ready(); off.gasOn = false
        var fault = ready(); fault.gasFault = true
        XCTAssertEqual(CalibrationFlow.blocker(for: off, connected: true), .gasOff)
        XCTAssertEqual(CalibrationFlow.blocker(for: fault, connected: true), .gasFault)
        XCTAssertEqual(CalibrationFlow.blocker(for: ready(), connected: false), .notConnected)
        XCTAssertEqual(CalibrationFlow.blocker(for: nil, connected: true), .notConnected)
        XCTAssertNil(CalibrationFlow.blocker(for: ready(), connected: true))
    }

    // MARK: - Kết quả

    func testSuccessReadsR0FromLog() {
        var flow = running()
        calibratingOff(&flow, now: 103)
        XCTAssertTrue(flow.wantsLog)
        flow.receive(log: log([calibrated(true, r0X100: 1034)]))
        XCTAssertEqual(flow.step, .result(.success(r0: 10.34)))
    }

    func testFailureFromLogShowsResult() {
        var flow = running()
        calibratingOff(&flow, now: 101)
        flow.receive(log: log([calibrated(false, r0X100: 0)]))
        XCTAssertEqual(flow.step, .result(.failed))
    }

    func testOldCalibrationInLogIsNotTakenAsResult() {
        let before = log([calibrated(true, r0X100: 900, at: 3)])
        var flow = running(baseline: before)
        calibratingOff(&flow, now: 101)
        flow.receive(log: before)
        XCTAssertEqual(flow.step, .running, "Kết quả cũ trước lúc đo không phải kết quả lần này")
        flow.receive(log: log([calibrated(true, r0X100: 900, at: 3), calibrated(true, r0X100: 1100, at: 3)]))
        XCTAssertEqual(flow.step, .result(.success(r0: 11)), "Cùng giây vẫn nhận ra là sự kiện mới")
    }

    func testNewBootMeansEveryCalibrationIsNew() {
        var flow = running(baseline: log(boot: 7, [calibrated(true, at: 3)]))
        calibratingOff(&flow, now: 101)
        flow.receive(log: log(boot: 8, [calibrated(false, at: 1)]))
        XCTAssertEqual(flow.step, .result(.failed))
    }

    func testNoAnswerAfterFifteenSecondsShowsTimeoutResult() {
        var flow = running()
        var s = ready()
        s.calibrating = true
        flow.update(status: s, now: 110)
        XCTAssertEqual(flow.step, .running)
        XCTAssertFalse(flow.wantsLog, "Đang đo thì chưa đọc nhật ký")
        flow.update(status: s, now: 115.5)
        XCTAssertEqual(flow.step, .result(.timedOut))
    }

    func testSendFailureShowsFailedResult() {
        var flow = running()
        flow.sendFailed()
        XCTAssertEqual(flow.step, .result(.failed))
    }

    func testRetryGoesBackToFirstStep() {
        var flow = running()
        flow.sendFailed()
        flow.retry()
        XCTAssertEqual(flow.step, .ventilate)
        XCTAssertEqual(flow.elapsed(at: 500), 0)
    }

    func testElapsedIsClampedToMeasureTime() {
        let flow = running()
        XCTAssertEqual(flow.elapsed(at: 101), 1)
        XCTAssertEqual(flow.elapsed(at: 130), CalibrationFlow.measureSec)
        XCTAssertEqual(flow.elapsed(at: 50), 0)
    }

    // MARK: - Chạy với bản Mô phỏng

    private func makeMonitor(_ link: SimulatedLink) -> VehicleMonitor {
        VehicleMonitor(link: link, services: MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                                             keepScreenOn: { _ in }, installSounds: {}))
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Điều kiện không đạt", file: file, line: line)
    }

    func testSessionWithSimulatedDeviceEndsWithR0() async {
        let link = SimulatedLink(sleeper: nil)
        let monitor = makeMonitor(link)
        var clock = 0.0
        let session = CalibrationSession(monitor: monitor, now: { clock })
        monitor.start()
        await waitUntil { monitor.status != nil && monitor.connection == .connected }
        XCTAssertNil(session.blocker)

        session.confirmVentilated()
        await session.run()
        XCTAssertEqual(session.flow.step, .running)

        link.advance(seconds: 3)
        clock = 3
        await waitUntil { monitor.status == link.latestStatus && monitor.status?.calibrating == false }
        await session.tick()
        XCTAssertEqual(session.flow.step, .result(.success(r0: 10.34)))
    }

    func testSessionWithFaultySensorDoesNotRun() async {
        let link = SimulatedLink(scenario: .sensorFault, sleeper: nil)
        let monitor = makeMonitor(link)
        let session = CalibrationSession(monitor: monitor, now: { 0 })
        monitor.start()
        await waitUntil { monitor.status != nil && monitor.connection == .connected }
        session.confirmVentilated()
        await session.run()
        XCTAssertEqual(session.blocker, .gasFault, "Cảm biến hỏng thì không cho đo")
        XCTAssertEqual(session.flow.step, .warmupCheck)
    }
}
