import XCTest
@testable import App

/// Đếm số lần gửi, kể cả lần lỗi; lỗi trước khi thành công do test đặt.
private final class CountingNotifier: RelativeNotifier, @unchecked Sendable {
    let platform: RelativeMessage.Platform
    var error: BotError?
    var failuresBeforeSuccess = Int.max
    private(set) var attempts = 0
    private(set) var texts: [String] = []

    init(_ platform: RelativeMessage.Platform, error: BotError? = nil) {
        self.platform = platform
        self.error = error
    }

    func checkToken() async throws -> BotIdentity { BotIdentity(id: "1", name: "Bot", username: "bot") }
    func fetchUpdates(after offset: Int?) async throws -> [BotUpdate] { [] }

    func send(text: String, location: RelativeMessage.Coordinate?, chatID: String) async throws {
        attempts += 1
        if let error, attempts <= failuresBeforeSuccess { throw error }
        texts.append(text)
    }
}

@MainActor
private final class FakeBackground: BackgroundTasking {
    private(set) var begun = 0
    private(set) var ended: [Int] = []
    func begin(expiration: @escaping @MainActor () -> Void) -> Int? { begun += 1; return begun }
    func end(_ id: Int) { ended.append(id) }
}

private final class Clock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_700_000_000)
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

private final class SleepLog: @unchecked Sendable {
    var durations: [Duration] = []
}

@MainActor
final class RelativeAlertCoordinatorTests: XCTestCase {
    private var clock: Clock!
    private var telegram: CountingNotifier!
    private var zalo: CountingNotifier!
    private var notifications: FakeNotifications!
    private var background: FakeBackground!
    private var sleeps: SleepLog!
    private var outcomes: [RelativeAlertOutcome] = []
    private var enabled = true
    private var locationCalls = 0
    private var realNotifierRequests = 0
    private var coordinator: RelativeAlertCoordinator!

    private let both = [RelativeRecipient(platform: .telegram, chatID: "t1"),
                        RelativeRecipient(platform: .zalo, chatID: "z1")]

    override func setUp() async throws {
        clock = Clock()
        telegram = CountingNotifier(.telegram)
        zalo = CountingNotifier(.zalo)
        notifications = FakeNotifications()
        background = FakeBackground()
        sleeps = SleepLog()
        outcomes = []
        enabled = true
        locationCalls = 0
        realNotifierRequests = 0
        makeCoordinator(recipients: both)
    }

    private func makeCoordinator(recipients: [RelativeRecipient]) {
        let clock = clock!, sleeps = sleeps!
        coordinator = RelativeAlertCoordinator(
            isEnabled: { [unowned self] in enabled },
            recipients: { recipients },
            notifier: { [unowned self] platform in
                realNotifierRequests += 1
                return platform == .telegram ? telegram : zalo
            },
            resolveLocation: { [unowned self] in
                locationCalls += 1
                return .current(GeoPoint(latitude: 21.0, longitude: 105.8))
            },
            userName: { "An" },
            userPhone: { "0901234567" },
            notifications: notifications,
            background: background,
            record: { [unowned self] outcome, _, _ in outcomes.append(outcome) },
            now: { clock.date },
            sleep: { sleeps.durations.append($0) })
    }

    /// Đưa khung vào, tua đồng hồ rồi chờ gửi xong.
    private func raise(_ alarm: AlarmType, silenced: Bool = false, simulated: Bool = false, after seconds: TimeInterval = 0) async {
        coordinator.update(.sample(alarm: alarm, silenced: silenced), simulated: simulated)
        clock.advance(seconds)
        coordinator.tick()
        await coordinator.waitForDeliveries()
    }

    // MARK: - Tiêu chí 1

    func testSendsOnceAfterSixtySecondsToEveryLinkedRelative() async {
        await raise(.person)
        await raise(.person, after: 59)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0, "chưa đủ 60 giây")

        await raise(.person, after: 1)
        XCTAssertEqual(telegram.texts.count, 1)
        XCTAssertEqual(zalo.texts.count, 1)
        XCTAssertEqual(outcomes, [.sent(telegram: 1, zalo: 1)])

        await raise(.person, after: 300)
        XCTAssertEqual(telegram.texts.count, 1, "mỗi đợt báo động chỉ gửi một lần")
        XCTAssertEqual(zalo.texts.count, 1)
    }

    func testMessageCarriesLocationFromParkingLocator() async {
        await raise(.gasDanger)
        coordinator.update(.sample(alarm: .gasDanger), simulated: false)
        await raise(.gasDanger, after: 60)
        XCTAssertEqual(locationCalls, 1)
        XCTAssertTrue(telegram.texts.first?.contains("21.0") == true || telegram.texts.first?.contains("21,0") == true)
    }

    func testCountdownReportsRemainingSeconds() async {
        await raise(.person)
        XCTAssertEqual(coordinator.secondsRemaining(at: clock.date), 60)
        XCTAssertEqual(coordinator.secondsRemaining(at: clock.date.addingTimeInterval(15)), 45)
        XCTAssertEqual(coordinator.countdownText(at: clock.date.addingTimeInterval(15)), "Sẽ báo người thân sau 0:45")
        await raise(.gasWarn)
    }

    func testAcknowledgeBeforeSixtySecondsSendsNothing() async {
        await raise(.person)
        coordinator.acknowledge()
        XCTAssertNil(coordinator.countdownStart)
        await raise(.person, after: 120)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
        XCTAssertTrue(outcomes.isEmpty)
    }

    func testSilenceBeforeSixtySecondsSendsNothing() async {
        await raise(.gasDanger)
        await raise(.gasDanger, silenced: true, after: 30)
        await raise(.gasDanger, silenced: true, after: 90)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
    }

    func testCancelBeforeSixtySecondsSendsNothing() async {
        await raise(.critical)
        coordinator.cancel()
        await raise(.critical, after: 200)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
        XCTAssertNil(coordinator.secondsRemaining(at: clock.date))
    }

    func testGasWarnNeverSends() async {
        await raise(.gasWarn)
        await raise(.gasWarn, after: 600)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
        XCTAssertNil(coordinator.countdownStart)
    }

    func testAlarmEndingBeforeSixtySecondsSendsNothing() async {
        await raise(.person)
        await raise(.none, after: 30)
        await raise(.none, after: 100)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
    }

    // MARK: - Tiêu chí 2

    func testHigherLevelSendsExactlyOneMoreTime() async {
        await raise(.person)
        await raise(.person, after: 60)
        XCTAssertEqual(telegram.texts.count, 1)

        await raise(.critical, after: 10)
        await raise(.critical, after: 60)
        await raise(.critical, after: 600)
        XCTAssertEqual(telegram.texts.count, 2)
        XCTAssertEqual(zalo.texts.count, 2)
        XCTAssertEqual(outcomes.count, 2)
    }

    func testLowerLevelAfterSendDoesNotSendAgain() async {
        await raise(.critical)
        await raise(.critical, after: 60)
        await raise(.person, after: 5)
        await raise(.person, after: 300)
        XCTAssertEqual(telegram.texts.count, 1)
    }

    func testDisabledDoesNothingAtAll() async {
        enabled = false
        await raise(.critical)
        await raise(.critical, after: 600)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
        XCTAssertEqual(locationCalls, 0)
        XCTAssertEqual(background.begun, 0)
        XCTAssertTrue(outcomes.isEmpty)
        XCTAssertNil(coordinator.countdownStart)
    }

    func testTurningOffDuringCountdownCancelsIt() async {
        await raise(.person)
        enabled = false
        await raise(.person, after: 100)
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
    }

    // MARK: - Tiêu chí 3

    func testFailedSendRetriesAtMostThreeTimesWithinTwoMinutes() async {
        telegram.error = .network
        makeCoordinator(recipients: [both[0]])
        await raise(.person)
        await raise(.person, after: 60)

        XCTAssertEqual(telegram.attempts, 4, "một lần gửi và ba lần thử lại")
        XCTAssertEqual(sleeps.durations.count, 3)
        let waited = sleeps.durations.reduce(Duration.zero, +)
        XCTAssertLessThanOrEqual(waited, .seconds(120))
        XCTAssertEqual(outcomes, [.failed(.network)])
        XCTAssertTrue(notifications.scheduled.contains(.relativeAlertFailed), "nhắc người dùng tự gọi")
        XCTAssertEqual(coordinator.lastResult, "Không gửi được: mất mạng")
    }

    func testRetrySucceedsOnSecondTryWithoutReminder() async {
        telegram.error = .network
        telegram.failuresBeforeSuccess = 1
        makeCoordinator(recipients: [both[0]])
        await raise(.person)
        await raise(.person, after: 60)

        XCTAssertEqual(telegram.attempts, 2)
        XCTAssertEqual(outcomes, [.sent(telegram: 1, zalo: 0)])
        XCTAssertFalse(notifications.scheduled.contains(.relativeAlertFailed))
    }

    func testBlockedBotIsNotRetried() async {
        telegram.error = .blocked
        makeCoordinator(recipients: [both[0]])
        await raise(.person)
        await raise(.person, after: 60)
        XCTAssertEqual(telegram.attempts, 1)
        XCTAssertEqual(outcomes, [.failed(.blocked)])
        XCTAssertTrue(notifications.scheduled.contains(.relativeAlertFailed))
    }

    func testNoLinkedRelativeIsReportedAsFailure() async {
        makeCoordinator(recipients: [])
        await raise(.person)
        await raise(.person, after: 60)
        XCTAssertEqual(outcomes, [.failed(.noRecipients)])
        XCTAssertTrue(notifications.scheduled.contains(.relativeAlertFailed))
    }

    func testOneChannelFailingStillReportsCountsPerChannel() async {
        zalo.error = .network
        await raise(.person)
        await raise(.person, after: 60)
        XCTAssertEqual(outcomes, [.sent(telegram: 1, zalo: 0)])
        XCTAssertEqual(zalo.attempts, 4)
        XCTAssertTrue(notifications.scheduled.contains(.relativeAlertFailed), "còn người chưa nhận được")
    }

    func testResultTextForHistoryHasChannelCounts() {
        let components = DateComponents(calendar: .current, year: 2026, month: 3, day: 5, hour: 8, minute: 5)
        let time = components.date!
        XCTAssertEqual(RelativeAlertCoordinator.text(.sent(telegram: 2, zalo: 1), at: time),
                       "Đã báo người thân lúc 08:05 (Telegram: 2, Zalo: 1)")
        XCTAssertEqual(RelativeAlertCoordinator.text(.failed(.network), at: time), "Không gửi được: mất mạng")
        XCTAssertEqual(RelativeAlertCoordinator.text(.simulated, at: time), "Đã báo (mô phỏng)")
    }

    func testHistoryEntriesShowCountsAndFailure() throws {
        let sent = HistoryEntry(id: "a", at: clock.date, code: HistoryAppEvent.relativesAlerted, arg: 2, value: 1,
                                fromDeviceLog: false)
        XCTAssertEqual(sent.title, "Đã báo người thân")
        XCTAssertEqual(sent.detail, "Telegram: 2, Zalo: 1")
        let failed = HistoryEntry(id: "b", at: clock.date, code: HistoryAppEvent.relativesFailed,
                                  arg: RelativeFailure.network.rawValue, value: 0, fromDeviceLog: false)
        XCTAssertEqual(failed.title, "Không gửi được: mất mạng")
        let fake = HistoryEntry(id: "c", at: clock.date, code: HistoryAppEvent.relativesSimulated, arg: 0, value: 0,
                                fromDeviceLog: false)
        XCTAssertEqual(fake.title, "Đã báo (mô phỏng)")
    }

    func testHistoryStoreKeepsRelativeEvent() async throws {
        let store = HistoryStore.inMemory()
        store.record(.sent(telegram: 1, zalo: 2), at: clock.date, simulated: false)
        let entries = store.events(since: clock.date.addingTimeInterval(-60), simulated: false)
        let entry = try XCTUnwrap(entries.first { $0.code == HistoryAppEvent.relativesAlerted })
        XCTAssertEqual(entry.arg, 1)
        XCTAssertEqual(entry.value, 2)
    }

    func testSendRunsInsideABackgroundTask() async {
        await raise(.person)
        await raise(.person, after: 60)
        XCTAssertEqual(background.begun, 1)
        XCTAssertEqual(background.ended, [1])
        XCTAssertFalse(coordinator.isSending)
    }

    // MARK: - Tiêu chí 4

    func testSimulatedModeUsesFakeSenderAndRecordsSimulated() async {
        await raise(.person, simulated: true)
        await raise(.person, simulated: true, after: 60)

        XCTAssertEqual(realNotifierRequests, 0, "không đụng bộ gửi thật")
        XCTAssertEqual(telegram.attempts + zalo.attempts, 0)
        XCTAssertEqual(locationCalls, 0)
        XCTAssertEqual(outcomes, [.simulated])
        XCTAssertEqual(coordinator.lastResult, "Đã báo (mô phỏng)")
    }

    func testSimulatedModeStillSendsOnlyOncePerLevel() async {
        await raise(.critical, simulated: true)
        await raise(.critical, simulated: true, after: 60)
        await raise(.critical, simulated: true, after: 500)
        XCTAssertEqual(outcomes, [.simulated])
    }
}
