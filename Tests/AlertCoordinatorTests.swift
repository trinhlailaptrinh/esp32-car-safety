import XCTest
@testable import App

@MainActor
final class AlertCoordinatorTests: XCTestCase {
    private var notifications: FakeNotifications!
    private var sound: FakeSound!
    private var coordinator: AlertCoordinator!
    private let lost = LinkConnection.disconnected("Mất kết nối.")

    override func setUp() async throws {
        notifications = FakeNotifications()
        sound = FakeSound()
        coordinator = AlertCoordinator(sound: sound, notifications: notifications)
    }

    // MARK: - Tiêu chí 3

    func testRisingAlarmPlaysAndNotifiesOnce() {
        coordinator.update(.sample())
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.update(.sample(alarm: .gasDanger))

        XCTAssertEqual(sound.played, [.gasDanger])
        XCTAssertEqual(notifications.scheduled, [.alarm(.gasDanger)])
        XCTAssertTrue(coordinator.showsAlarmScreen)
    }

    func testAlarmNotificationIsTimeSensitiveWithSiren() {
        let n = AlertNotification.alarm(.person)
        XCTAssertTrue(n.timeSensitive)
        XCTAssertEqual(n.sound, .siren)
        XCTAssertNil(n.delay)
    }

    func testEachHigherLevelNotifiesAgain() {
        coordinator.update(.sample(alarm: .gasWarn))
        coordinator.update(.sample(alarm: .critical))
        XCTAssertEqual(notifications.scheduled, [.alarm(.gasWarn), .alarm(.critical)])
        XCTAssertEqual(sound.played, [.gasWarn, .critical])
    }

    func testLowerLevelChangesSirenWithoutNotifying() {
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.update(.sample(alarm: .gasWarn))
        XCTAssertEqual(sound.played, [.gasDanger, .gasWarn])
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    func testBackToNoneStops() {
        coordinator.update(.sample(alarm: .person))
        coordinator.update(.sample())

        XCTAssertFalse(sound.isPlaying)
        XCTAssertFalse(coordinator.showsAlarmScreen)
    }

    func testSilencedAlarmDoesNotPlayOrNotify() {
        coordinator.update(.sample(alarm: .gasDanger, silenced: true))

        XCTAssertTrue(sound.played.isEmpty)
        XCTAssertTrue(notifications.scheduled.isEmpty)
        XCTAssertFalse(coordinator.showsAlarmScreen)
    }

    func testSilencingWhilePlayingStopsSiren() {
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.update(.sample(alarm: .gasDanger, silenced: true))
        XCTAssertFalse(sound.isPlaying)
    }

    /// Hết 5 phút tắt tiếng mà khí còn cao: phải kêu và báo lại.
    func testSilenceExpiringPlaysAndNotifiesAgain() {
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.update(.sample(alarm: .gasDanger, silenced: true))
        coordinator.update(.sample(alarm: .gasDanger))
        XCTAssertEqual(sound.played.count, 2)
        XCTAssertEqual(notifications.scheduled.count, 2)
    }

    /// Thử Nghiệm Viên TC3: đã tắt tiếng thì màn chính không còn nút xác nhận và chữ của màn báo động.
    func testSilencedMainScreenDoesNotLookLikeAlarmScreen() {
        let silenced = DeviceStatus.sample(alarm: .gasDanger, silenced: true)
        XCTAssertFalse(silenced.needsAcknowledge)
        XCTAssertNotEqual(silenced.alarmHeadline, AlarmType.gasDanger.title)
        XCTAssertTrue(silenced.alarmHeadline.contains(AlarmType.gasDanger.title), "vẫn phải nói rõ còn khí nguy hiểm")
        XCTAssertNotEqual(silenced.alarmDetail, AlarmType.gasDanger.advice)
        XCTAssertTrue(silenced.alarmDetail.contains(AlarmType.gasDanger.advice))

        let active = DeviceStatus.sample(alarm: .gasDanger)
        XCTAssertTrue(active.needsAcknowledge)
        XCTAssertEqual(active.alarmHeadline, AlarmType.gasDanger.title)
        XCTAssertFalse(DeviceStatus.sample().needsAcknowledge)
    }

    func testAcknowledgeStopsSirenAtOnce() {
        coordinator.update(.sample(alarm: .person))
        coordinator.acknowledge()
        XCTAssertFalse(sound.isPlaying)
    }

    /// Lệnh không tới mạch thì mạch vẫn báo: khung sau phải kêu lại, không gửi thêm thông báo.
    func testAcknowledgeNotHonouredByDevicePlaysAgain() {
        coordinator.update(.sample(alarm: .person))
        coordinator.acknowledge()
        coordinator.update(.sample(alarm: .person))
        XCTAssertTrue(sound.isPlaying)
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    // MARK: - Tiêu chí 4

    func testLosingLinkDuringAlarmKeepsScreenAndSaysSo() throws {
        coordinator.update(.sample(alarm: .critical))
        coordinator.connectionChanged(to: lost)

        XCTAssertTrue(coordinator.showsAlarmScreen, "không được coi là hết nguy hiểm")
        XCTAssertEqual(coordinator.alarm, .critical)
        XCTAssertTrue(sound.isPlaying, "còi vẫn kêu")
        XCTAssertEqual(sound.stops, 0)
        XCTAssertTrue(try XCTUnwrap(coordinator.linkLostNotice).contains("Mất kết nối"))
    }

    func testSignalLostDuringAlarmKeepsScreen() {
        coordinator.update(.sample(alarm: .person))
        coordinator.connectionChanged(to: .signalLost)
        XCTAssertTrue(coordinator.showsAlarmScreen)
        XCTAssertNotNil(coordinator.linkLostNotice)
        XCTAssertTrue(sound.isPlaying)
    }

    func testLosingLinkDuringAlarmNotifiesOnceInBackground() {
        coordinator.update(.sample(alarm: .person))
        coordinator.connectionChanged(to: lost)
        coordinator.connectionChanged(to: .connecting)
        coordinator.connectionChanged(to: lost)

        XCTAssertEqual(notifications.scheduled, [.alarm(.person), .linkLostDuringAlarm(.person)])
    }

    func testReconnectClearsNoticeWithoutRepeatingAlarm() {
        coordinator.update(.sample(alarm: .person))
        coordinator.connectionChanged(to: lost)
        coordinator.connectionChanged(to: .connected)
        coordinator.update(.sample(alarm: .person))

        XCTAssertNil(coordinator.linkLostNotice)
        XCTAssertEqual(sound.played, [.person])
        XCTAssertEqual(notifications.scheduled.count, 2)
    }

    func testReconnectWithAlarmOverEndsIt() {
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.connectionChanged(to: lost)
        coordinator.connectionChanged(to: .connected)
        coordinator.update(.sample())

        XCTAssertFalse(coordinator.showsAlarmScreen)
        XCTAssertFalse(sound.isPlaying)
    }

    /// Không gửi được lệnh khi mất kết nối, nên phải có đường thoát khỏi màn báo động.
    func testAcknowledgeWhileLostLeavesScreenUntilNextFrame() {
        coordinator.update(.sample(alarm: .person))
        coordinator.connectionChanged(to: lost)
        coordinator.acknowledge()
        XCTAssertFalse(coordinator.showsAlarmScreen)
        XCTAssertFalse(sound.isPlaying)

        coordinator.connectionChanged(to: .connected)
        coordinator.update(.sample(alarm: .person))
        XCTAssertTrue(coordinator.showsAlarmScreen, "mạch vẫn báo thì màn báo động quay lại")
        XCTAssertTrue(sound.isPlaying)
    }

    func testLosingLinkWithoutAlarmHasNoNotice() {
        coordinator.update(.sample())
        coordinator.connectionChanged(to: lost)
        XCTAssertNil(coordinator.linkLostNotice)
        XCTAssertTrue(notifications.scheduled.isEmpty, "ở xe đã có nhắc rời xe")
    }

    func testLosingLinkAtHomeStillTellsTheUser() {
        coordinator.update(.sample(placeHome: true))
        coordinator.connectionChanged(to: lost)
        XCTAssertEqual(notifications.scheduled, [.linkLost])
    }

    func testFirmwareMismatchClearsAlarm() {
        coordinator.update(.sample(alarm: .gasWarn))
        coordinator.connectionChanged(to: .needsFirmwareUpdate)
        XCTAssertFalse(coordinator.showsAlarmScreen)
        XCTAssertFalse(sound.isPlaying)
    }

    func testResetForgetsNotifiedLevel() {
        coordinator.update(.sample(alarm: .gasDanger))
        coordinator.reset()
        coordinator.update(.sample(alarm: .gasDanger))
        XCTAssertEqual(notifications.scheduled.count, 2)
    }
}
