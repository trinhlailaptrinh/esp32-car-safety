import SwiftData
import XCTest
@testable import App

@MainActor
final class HistoryStoreTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var store: HistoryStore!

    override func setUp() async throws {
        store = HistoryStore.inMemory()
    }

    private func status(co: UInt16 = 9, flammable: UInt16 = 64, uptime: UInt32 = 1000,
                        alarm: AlarmType = .none, parked: Bool = true,
                        gasValid: Bool = true) -> DeviceStatus {
        var s = DeviceStatus.sample(alarm: alarm)
        s.coPpm = co
        s.flammablePpm = flammable
        s.uptimeSec = uptime
        s.parked = parked
        s.gasValid = gasValid
        return s
    }

    private func log(bootId: UInt16 = 7, _ events: [LogEvent]) -> EventLog {
        EventLog(version: 1, bootId: bootId, events: events)
    }

    private func event(_ type: LogEventType, uptime: UInt32, arg: UInt8 = 0, value: UInt16 = 0) -> LogEvent {
        LogEvent(uptimeSec: uptime, type: type.rawValue, arg: arg, value: value)
    }

    // MARK: Lấy mẫu

    func testTakesOneSampleEveryTenSeconds() {
        for second in 0...35 {
            store.record(status(co: UInt16(second)), at: t0.addingTimeInterval(Double(second)), simulated: false)
        }
        let samples = store.samples(since: t0, simulated: false)
        XCTAssertEqual(samples.map(\.coPpm), [0, 10, 20, 30], "Khung mỗi giây chỉ giữ một mẫu mỗi 10 giây")
    }

    func testNineSecondsIsNotEnoughForNextSample() {
        XCTAssertTrue(store.record(status(), at: t0, simulated: false))
        XCTAssertFalse(store.record(status(), at: t0.addingTimeInterval(9.9), simulated: false))
        XCTAssertTrue(store.record(status(), at: t0.addingTimeInterval(10), simulated: false))
    }

    func testFrameWithoutValidGasReadingIsNotSampled() {
        // Đang làm nóng hay cảm biến khí tắt: số trong khung không có nghĩa, không được vẽ thành 0 ppm
        store.record(status(co: 0, flammable: 0, gasValid: false), at: t0, simulated: false)
        XCTAssertTrue(store.samples(since: t0, simulated: false).isEmpty)
    }

    func testClockMovedBackwardsDoesNotStopSampling() {
        store.record(status(), at: t0, simulated: false)
        XCTAssertTrue(store.record(status(), at: t0.addingTimeInterval(-3600), simulated: false),
                      "Đồng hồ máy bị chỉnh lùi thì vẫn phải ghi tiếp")
    }

    func testLoadSampleTimingFromExistingRecordsAfterRestart() throws {
        let container = try HistoryStore.makeContainer(inMemory: true)
        let first = HistoryStore(open: { container })
        first.record(status(), at: t0, simulated: false)
        let reopened = HistoryStore(open: { container })
        XCTAssertFalse(reopened.record(status(), at: t0.addingTimeInterval(5), simulated: false),
                       "Mở lại app giữa chừng không được ghi thêm mẫu trước 10 giây")
    }

    // MARK: Giữ 7 ngày

    func testDataOlderThanSevenDaysIsDeleted() {
        store.record(status(co: 1), at: t0, simulated: false)
        store.importLog(log([event(.powerOn, uptime: 900)]), latest: status(), receivedAt: t0, simulated: false)

        let later = t0.addingTimeInterval(HistoryStore.retention + 60)
        store.record(status(co: 2), at: later, simulated: false)

        XCTAssertEqual(store.samples(since: .distantPast, simulated: false).map(\.coPpm), [2])
        XCTAssertTrue(store.events(since: .distantPast, simulated: false).isEmpty)
    }

    func testDataExactlySevenDaysOldIsKept() {
        store.record(status(co: 1), at: t0, simulated: false)
        store.prune(now: t0.addingTimeInterval(HistoryStore.retention))
        XCTAssertEqual(store.samples(since: .distantPast, simulated: false).count, 1)
    }

    func testLogEventOlderThanSevenDaysIsNotImported() {
        let tenDays: UInt32 = 864_000
        let added = store.importLog(log([event(.powerOn, uptime: 5)]), latest: status(uptime: tenDays),
                                    receivedAt: t0, simulated: false)
        XCTAssertEqual(added, 0)
    }

    // MARK: Nhật ký thiết bị

    func testUptimeConvertsToClockTimeFromLatestFrame() {
        store.importLog(log([event(.powerOn, uptime: 100)]), latest: status(uptime: 1000),
                        receivedAt: t0, simulated: false)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).first?.at,
                       t0.addingTimeInterval(-900))
    }

    func testLogEventNewerThanFrameStaysAtReceiveTime() {
        // Nhật ký đọc sau khung vài nhịp nên có thể mới hơn khung: không được đẩy sang tương lai hay tràn u32
        store.importLog(log([event(.powerOn, uptime: 1005)]), latest: status(uptime: 1000),
                        receivedAt: t0, simulated: false)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).first?.at, t0)
    }

    func testReadingSameLogTwiceAddsNoDuplicates() {
        let entries = log([event(.powerOn, uptime: 1), event(.parkChanged, uptime: 40, arg: 1)])
        XCTAssertEqual(store.importLog(entries, latest: status(uptime: 1000), receivedAt: t0, simulated: false), 2)
        // Lần đọc sau có khung khác và giờ khác, khoá chống trùng vẫn phải khớp
        XCTAssertEqual(store.importLog(entries, latest: status(uptime: 1300),
                                       receivedAt: t0.addingTimeInterval(301), simulated: false), 0)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).count, 2)
    }

    func testSameUptimeAndTypeFromAnotherBootIsNewEvent() {
        let entries = [event(.powerOn, uptime: 1)]
        store.importLog(log(bootId: 1, entries), latest: status(), receivedAt: t0, simulated: false)
        XCTAssertEqual(store.importLog(log(bootId: 2, entries), latest: status(), receivedAt: t0, simulated: false), 1)
    }

    func testAlarmEventSeenInFrameIsNotDuplicatedByLog() {
        store.record(status(alarm: .none), at: t0, simulated: false)
        store.record(status(co: 60, uptime: 1001, alarm: .gasWarn), at: t0.addingTimeInterval(1), simulated: false)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).map(\.code), [1])

        let added = store.importLog(log([event(.alarmChanged, uptime: 1001, arg: 1, value: 60)]),
                                    latest: status(uptime: 1100), receivedAt: t0.addingTimeInterval(100),
                                    simulated: false)

        XCTAssertEqual(added, 0)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).count, 1)
    }

    func testFirstFrameDoesNotInventAlarmChange() {
        // Khung đầu sau khi nối chỉ cho biết hiện trạng; lúc đổi thật nằm trong nhật ký
        store.record(status(alarm: .gasWarn), at: t0, simulated: false)
        XCTAssertTrue(store.events(since: .distantPast, simulated: false).isEmpty)
    }

    func testFrameChangesBecomeEvents() {
        store.record(status(parked: false), at: t0, simulated: false)
        var next = status(parked: true)
        next.gasFault = true
        store.record(next, at: t0.addingTimeInterval(1), simulated: false)
        XCTAssertEqual(Set(store.events(since: .distantPast, simulated: false).map(\.code)),
                       [Int(LogEventType.parkChanged.rawValue), Int(LogEventType.sensorFault.rawValue)])
    }

    func testUnknownLogTypeIsKeptWithoutGuessingMeaning() {
        store.importLog(log([LogEvent(uptimeSec: 5, type: 200, arg: 0, value: 0)]),
                        latest: status(), receivedAt: t0, simulated: false)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).first?.title, "Sự kiện lạ (mã 200)")
    }

    // MARK: Mô phỏng tách khỏi thật

    func testSimulatedDataStaysOutOfRealHistory() {
        store.record(status(co: 11), at: t0, simulated: false)
        store.record(status(co: 22), at: t0, simulated: true)
        store.importLog(log([event(.powerOn, uptime: 1)]), latest: status(), receivedAt: t0, simulated: true)

        XCTAssertEqual(store.samples(since: .distantPast, simulated: false).map(\.coPpm), [11])
        XCTAssertEqual(store.samples(since: .distantPast, simulated: true).map(\.coPpm), [22])
        XCTAssertTrue(store.events(since: .distantPast, simulated: false).isEmpty)
    }

    func testSameLogKeyInSimulationDoesNotHideRealEvent() {
        let entries = log([event(.powerOn, uptime: 1)])
        store.importLog(entries, latest: status(), receivedAt: t0, simulated: true)
        XCTAssertEqual(store.importLog(entries, latest: status(), receivedAt: t0, simulated: false), 1)
    }

    func testSeedingScenarioFillsOnlySimulatedHistory() {
        store.record(status(co: 11), at: t0, simulated: false)

        store.seedSimulated(.gasRising, now: t0)

        XCTAssertEqual(store.samples(since: .distantPast, simulated: false).map(\.coPpm), [11])
        XCTAssertFalse(store.samples(since: t0.addingTimeInterval(-3600), simulated: true).isEmpty)
        XCTAssertFalse(store.events(since: .distantPast, simulated: true).isEmpty)
    }

    func testSeedingAgainReplacesPreviousScenario() {
        store.seedSimulated(.gasDanger, now: t0)
        let dangerPeak = store.samples(since: .distantPast, simulated: true).map(\.coPpm).max()

        store.seedSimulated(.normal, now: t0)

        let normalPeak = store.samples(since: .distantPast, simulated: true).map(\.coPpm).max()
        XCTAssertLessThan(normalPeak ?? .max, dangerPeak ?? 0)
    }

    func testSeededSamplesAreWithinRetentionAndNotInFuture() {
        store.seedSimulated(.normal, now: t0)
        let dates = store.samples(since: .distantPast, simulated: true).map(\.at)
        XCTAssertGreaterThanOrEqual(dates.min() ?? .distantPast, t0.addingTimeInterval(-HistoryStore.retention))
        XCTAssertLessThanOrEqual(dates.max() ?? .distantFuture, t0)
    }

    // MARK: Lỗi kho

    func testStoreThatCannotOpenReportsFailureAndRetryRecovers() throws {
        struct Broken: Error {}
        var shouldFail = true
        let container = try HistoryStore.makeContainer(inMemory: true)
        let broken = HistoryStore(open: {
            if shouldFail { throw Broken() }
            return container
        })

        XCTAssertNotNil(broken.failure)
        XCTAssertFalse(broken.record(status(), at: t0, simulated: false), "Lỗi kho không được làm hỏng giám sát")

        shouldFail = false
        broken.retry()

        XCTAssertNil(broken.failure)
        XCTAssertTrue(broken.record(status(), at: t0, simulated: false))
    }

    // MARK: Nối với thiết bị

    func testFeedReadsDeviceLogOnceAfterConnecting() async {
        let link = SimulatedLink(sleeper: nil)
        let feed = HistoryFeed(store: store)
        link.start()
        link.advance(seconds: 3)
        guard let frame = link.latestStatus else { return XCTFail("Thiếu khung") }

        feed.connectionChanged(.connected, simulated: true)
        await feed.received(frame, from: link, at: t0)
        await feed.received(frame, from: link, at: t0.addingTimeInterval(1))

        let events = store.events(since: .distantPast, simulated: true)
        XCTAssertEqual(events.filter { $0.code == Int(LogEventType.powerOn.rawValue) }.count, 1)
        XCTAssertEqual(events.first { $0.code == Int(LogEventType.powerOn.rawValue) }?.fromDeviceLog, true)
    }

    func testReconnectAddsEventWithCountOfNewLogEntries() async {
        let link = SimulatedLink(sleeper: nil)
        let feed = HistoryFeed(store: store)
        link.start()
        guard let frame = link.latestStatus else { return XCTFail("Thiếu khung") }

        feed.connectionChanged(.connected, simulated: true)
        await feed.received(frame, from: link, at: t0)
        feed.connectionChanged(.signalLost, simulated: true)
        feed.connectionChanged(.connected, simulated: true)
        await feed.received(frame, from: link, at: t0.addingTimeInterval(60))

        let titles = store.events(since: .distantPast, simulated: true).map(\.title)
        XCTAssertTrue(titles.contains("Mất kết nối"))
        XCTAssertTrue(titles.contains("Nối lại thiết bị"))
    }

    func testSwitchingLinkReadsLogOfNewLink() async {
        let first = UnreadableLogLink()  // mạch thật đọc được nhật ký
        first.broken = false
        let feed = HistoryFeed(store: store)
        feed.connectionChanged(.connected, simulated: false)
        await feed.received(status(), from: first, at: t0)
        let before = store.events(since: .distantPast, simulated: false).count

        // Đổi link huỷ task đang nghe nên feed không hề thấy mất nối
        feed.linkSwitched()
        let second = SimulatedLink(sleeper: nil)
        second.start()
        second.advance(seconds: 30)
        guard let next = second.latestStatus else { return XCTFail("Thiếu khung") }
        feed.connectionChanged(.connected, simulated: true)
        await feed.received(next, from: second, at: t0.addingTimeInterval(30))

        XCTAssertGreaterThan(before, 0)
        let powerOn = Int(LogEventType.powerOn.rawValue)
        XCTAssertEqual(store.events(since: .distantPast, simulated: true).filter { $0.code == powerOn }.count, 1)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).count, before,
                       "Nhật ký của link mới không được ghi vào nguồn cũ")
    }

    func testMonitorFeedsHistoryFromSimulatedLink() async throws {
        let link = SimulatedLink(sleeper: nil)
        let history = HistoryStore.inMemory()
        let services = MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                       keepScreenOn: { _ in }, installSounds: {})
        let monitor = VehicleMonitor(link: link, services: services, history: history)

        monitor.runScenario(.gasRising)

        XCTAssertTrue(history.hasData(simulated: true), "Bật kịch bản phải có lịch sử mẫu")
        XCTAssertFalse(history.hasData(simulated: false), "Lịch sử mẫu không được lẫn vào thiết bị thật")
    }

    func testUnreadableLogShowsFailureButKeepsSampling() async {
        let link = UnreadableLogLink()
        let feed = HistoryFeed(store: store)

        feed.connectionChanged(.connected, simulated: false)
        await feed.received(status(), from: link, at: t0)

        XCTAssertNotNil(feed.logFailure)
        XCTAssertEqual(store.samples(since: t0, simulated: false).count, 1)

        link.broken = false
        await feed.retryLog(from: link, latest: status(), at: t0.addingTimeInterval(1))
        XCTAssertNil(feed.logFailure)
        XCTAssertEqual(store.events(since: .distantPast, simulated: false).count, 1)
    }

    // MARK: Trạng thái màn

    func testScreenWithoutDataIsEmptyNotChart() {
        let snapshot = HistorySnapshot.make(samples: [], events: [], range: .day, now: t0)
        XCTAssertTrue(snapshot.isEmpty)
        XCTAssertEqual(HistoryScreenState.resolve(snapshot: snapshot, reading: false, failure: nil), .empty)
    }

    func testScreenStates() {
        let filled = HistorySnapshot.make(samples: [HistoryPoint(at: t0, coPpm: 9, flammablePpm: 64)],
                                          events: [], range: .day, now: t0)
        let empty = HistorySnapshot.make(samples: [], events: [], range: .day, now: t0)

        XCTAssertEqual(HistoryScreenState.resolve(snapshot: nil, reading: false, failure: nil), .loading)
        XCTAssertEqual(HistoryScreenState.resolve(snapshot: empty, reading: true, failure: nil), .loading)
        XCTAssertEqual(HistoryScreenState.resolve(snapshot: empty, reading: false, failure: "x"), .failed("x"))
        XCTAssertEqual(HistoryScreenState.resolve(snapshot: nil, reading: false, failure: "x"), .failed("x"))
        XCTAssertEqual(HistoryScreenState.resolve(snapshot: filled, reading: true, failure: "x"), .content)
    }

    func testEmptyRangeWithOlderDataIsNotEmptyScreen() {
        // Dữ liệu 3 giờ trước, chọn 1 giờ: màn vẫn có nội dung, chỉ biểu đồ báo không có mẫu
        let old = HistoryPoint(at: t0.addingTimeInterval(-10_800), coPpm: 9, flammablePpm: 64)
        let snapshot = HistorySnapshot.make(samples: [old], events: [], range: .hour, now: t0, hasOlderData: true)
        XCTAssertFalse(snapshot.isEmpty)
        XCTAssertTrue(snapshot.points.isEmpty)
        XCTAssertNil(snapshot.peakCO)
    }

    // MARK: Dữ liệu biểu đồ

    private func points(count: Int, every seconds: Double, co: (Int) -> Int = { _ in 5 }) -> [HistoryPoint] {
        let start = t0.addingTimeInterval(-seconds * Double(count))
        return (0..<count).map {
            HistoryPoint(at: start.addingTimeInterval(seconds * Double($0)), coPpm: co($0), flammablePpm: 64)
        }
    }

    func testFewPointsAreKeptAsIs() {
        let raw = points(count: 50, every: 10)
        XCTAssertEqual(HistoryChartData.condense(raw, range: .hour), raw)
    }

    func testManyPointsAreCondensedWithoutHidingPeak() {
        let raw = points(count: 8640, every: 10) { $0 == 4321 ? 240 : 5 }
        let condensed = HistoryChartData.condense(raw, range: .day)
        XCTAssertLessThanOrEqual(condensed.count, HistoryChartData.maxPoints)
        XCTAssertEqual(condensed.map(\.coPpm).max(), 240, "Gộp điểm không được làm mất đỉnh CO")
    }

    func testGapBetweenSamplesIsReported() {
        let before = points(count: 10, every: 10)
        let after = HistoryPoint(at: t0.addingTimeInterval(3600), coPpm: 1, flammablePpm: 1)
        let gaps = HistoryChartData.gaps(in: before + [after], range: .day, now: t0.addingTimeInterval(3600))
        XCTAssertEqual(gaps.map(\.end), [after.at])
    }

    func testSegmentsBreakAtGaps() {
        let before = points(count: 10, every: 10)
        let after = HistoryPoint(at: t0.addingTimeInterval(3600), coPpm: 1, flammablePpm: 1)
        let now = t0.addingTimeInterval(3610)
        let all = before + [after]
        let segments = HistoryChartData.segments(of: all, gaps: HistoryChartData.gaps(in: all, range: .day, now: now))
        XCTAssertEqual(segments.map(\.count), [10, 1], "Không được nối đường liền qua lúc không có mẫu")
    }

    func testSilenceUntilNowDoesNotSplitTheLine() {
        let raw = points(count: 5, every: 10)
        let now = t0.addingTimeInterval(3600)
        let segments = HistoryChartData.segments(of: raw, gaps: HistoryChartData.gaps(in: raw, range: .day, now: now))
        XCTAssertEqual(segments.map(\.count), [5])
    }

    func testSpokenSummaryCarriesPeaksAndEstimateWording() {
        let raw = points(count: 20, every: 10) { $0 == 7 ? 118 : 9 }
        let summary = HistorySnapshot.make(samples: raw, events: [], range: .hour, now: t0).spokenSummary
        XCTAssertTrue(summary.contains("CO cao nhất 118 ppm ước lượng"), summary)
        XCTAssertTrue(summary.contains("khí cháy cao nhất"), summary)
    }

    func testSpokenSummaryWithoutSamplesSaysSoInsteadOfZero() {
        let summary = HistorySnapshot.make(samples: [], events: [], range: .hour, now: t0).spokenSummary
        XCTAssertTrue(summary.contains("Chưa có mẫu"), summary)
        XCTAssertFalse(summary.contains("0 ppm"), summary)
    }

    func testOneMissedSampleIsNotAGap() {
        XCTAssertTrue(HistoryChartData.gaps(in: points(count: 30, every: 20), range: .hour, now: t0).isEmpty)
    }

    func testSilenceUntilNowIsAGap() {
        let raw = points(count: 5, every: 10)
        let now = t0.addingTimeInterval(3600)
        XCTAssertEqual(HistoryChartData.gaps(in: raw, range: .day, now: now).last?.end, now)
    }

    func testPeaksCarryValueAndTime() {
        let raw = points(count: 20, every: 10) { $0 == 7 ? 118 : 9 }
        let snapshot = HistorySnapshot.make(samples: raw, events: [], range: .hour, now: t0)
        XCTAssertEqual(snapshot.peakCO?.ppm, 118)
        XCTAssertEqual(snapshot.peakCO?.at, raw[7].at)
        XCTAssertEqual(snapshot.peakFlammable?.ppm, 64)
    }

    func testRangeBoundaries() {
        XCTAssertEqual(HistoryRange.hour.start(now: t0), t0.addingTimeInterval(-3600))
        XCTAssertEqual(HistoryRange.week.start(now: t0), t0.addingTimeInterval(-HistoryStore.retention))
    }

    func testChartFractionPutsThresholdsOnSharedLine() {
        XCTAssertEqual(HistoryPoint(at: t0, coPpm: 50, flammablePpm: 1000).coFraction,
                       HistoryPoint(at: t0, coPpm: 50, flammablePpm: 1000).flammableFraction, accuracy: 0.0001)
        XCTAssertEqual(HistoryPoint(at: t0, coPpm: 200, flammablePpm: 5000).coFraction,
                       HistoryPoint(at: t0, coPpm: 200, flammablePpm: 5000).flammableFraction, accuracy: 0.0001)
    }

    // MARK: Chữ sự kiện

    func testEventTitlesFollowProtocolMeaning() {
        func title(_ type: LogEventType, arg: Int = 0, value: Int = 0) -> String {
            HistoryEventText.title(code: Int(type.rawValue), arg: arg, value: value)
        }
        XCTAssertEqual(title(.alarmChanged, arg: 1), "Cảnh báo khí độc")
        XCTAssertEqual(title(.alarmChanged, arg: 0), "Về an toàn")
        XCTAssertEqual(title(.parkChanged, arg: 1), "Bật đỗ xe")
        XCTAssertEqual(title(.parkChanged, arg: 0), "Tắt đỗ xe")
        XCTAssertEqual(title(.acknowledged, arg: 1), "Xác nhận trên app")
        XCTAssertEqual(title(.calibrated, arg: 0), "Hiệu chuẩn lỗi")
        XCTAssertEqual(title(.sensorToggled, arg: 1, value: 0), "Tắt radar")
        XCTAssertEqual(title(.sensorFault, arg: 0), "Lỗi cảm biến khí")
    }

    func testClockTextShowsDayOnlyForOtherDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        let noon = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12, minute: 5)) ?? t0
        XCTAssertEqual(HistoryEventText.clock(noon, now: noon, calendar: calendar), "12:05")
        XCTAssertEqual(HistoryEventText.clock(noon, now: noon.addingTimeInterval(86_400), calendar: calendar),
                       "09/03 12:05")
    }
}

/// Liên kết đọc nhật ký lỗi theo ý test; phần còn lại không dùng tới.
@MainActor
private final class UnreadableLogLink: DeviceLink {
    var broken = true
    let isSimulated = false
    var connection: LinkConnection = .connected
    var latestStatus: DeviceStatus? = nil
    func start() {}
    func stop() {}
    func connectionUpdates() -> AsyncStream<LinkConnection> { AsyncStream { $0.finish() } }
    func statusUpdates() -> AsyncStream<DeviceStatus> { AsyncStream { $0.finish() } }
    func send(_ command: DeviceCommand) async throws {}
    func readLog() async throws -> EventLog {
        if broken { throw DeviceLinkError.logUnreadable }
        return EventLog(version: 1, bootId: 3, events: [LogEvent(uptimeSec: 1, type: 7, arg: 0, value: 0)])
    }
}
