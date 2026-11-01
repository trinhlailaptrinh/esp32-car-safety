import UserNotifications
import XCTest
@testable import App

@MainActor
final class LeftVehicleReminderTests: XCTestCase {
    private var notifications: FakeNotifications!
    private var reminder: LeftVehicleReminder!
    private let lost = LinkConnection.disconnected("Mất kết nối.")

    override func setUp() async throws {
        notifications = FakeNotifications()
        reminder = LeftVehicleReminder(notifications: notifications)
    }

    private func connect(_ status: DeviceStatus? = .sample()) {
        reminder.connectionChanged(to: .connected, lastStatus: status)
    }

    func testLosingConnectionSchedulesReminderAfter15Seconds() throws {
        connect()
        reminder.connectionChanged(to: lost, lastStatus: .sample())

        XCTAssertEqual(notifications.scheduled.count, 1)
        let n = try XCTUnwrap(notifications.scheduled.first)
        XCTAssertEqual(n.delay, 15)
        XCTAssertTrue(n.timeSensitive)
        XCTAssertEqual(n.title, "Bạn vừa rời xe?")
        XCTAssertEqual(n.body, "Hãy kiểm tra hàng ghế sau.")
    }

    /// Phải là trigger của hệ thống thì app bị treo nền vẫn nhắc.
    func testReminderUsesSystemTimeIntervalTrigger() throws {
        let request = SystemNotifications.request(for: LeftVehicleReminder.notification(lastStatus: .sample()))
        let trigger = try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(trigger.timeInterval, 15)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(request.content.interruptionLevel, .timeSensitive)
    }

    func testReconnectCancelsReminder() {
        connect()
        reminder.connectionChanged(to: lost, lastStatus: .sample())
        reminder.connectionChanged(to: .connecting, lastStatus: .sample())
        XCTAssertEqual(notifications.scheduled.count, 1, "đang thử nối lại không đặt lịch lần hai")

        let before = notifications.cancelled.count
        connect()
        XCTAssertEqual(Array(notifications.cancelled.dropFirst(before)), [AlertNotification.leftVehicleId])
    }

    func testDropIntoAutomaticReconnectAlsoSchedules() {
        connect()
        reminder.connectionChanged(to: .connecting, lastStatus: .sample())
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    func testSignalLostSchedulesAndFramesReturningCancels() {
        connect()
        reminder.connectionChanged(to: .signalLost, lastStatus: .sample())
        XCTAssertEqual(notifications.scheduled.count, 1)

        reminder.connectionChanged(to: lost, lastStatus: .sample())
        XCTAssertEqual(notifications.scheduled.count, 1, "mất hẳn sau đó không đặt lại")

        let before = notifications.cancelled.count
        connect()
        XCTAssertEqual(notifications.cancelled.count, before + 1)
    }

    func testUserDisconnectDoesNotSchedule() {
        connect()
        reminder.userDisconnected()
        reminder.connectionChanged(to: lost, lastStatus: .sample())
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testUserDisconnectCancelsPendingReminder() {
        connect()
        reminder.connectionChanged(to: lost, lastStatus: .sample())
        let before = notifications.cancelled.count
        reminder.userDisconnected()
        XCTAssertEqual(Array(notifications.cancelled.dropFirst(before)), [AlertNotification.leftVehicleId])
    }

    func testRemindsAgainAfterReconnectFollowingUserDisconnect() {
        connect()
        reminder.userDisconnected()
        connect()
        reminder.connectionChanged(to: lost, lastStatus: .sample())
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    func testHomePlacementDoesNotSchedule() {
        connect(.sample(placeHome: true))
        reminder.connectionChanged(to: lost, lastStatus: .sample(placeHome: true))
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testNeverConnectedDoesNotSchedule() {
        reminder.connectionChanged(to: lost, lastStatus: .sample())
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testNoFrameYetDoesNotSchedule() {
        connect(nil)
        reminder.connectionChanged(to: lost, lastStatus: nil)
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testFirmwareMismatchIsNotLeavingTheVehicle() {
        connect()
        reminder.connectionChanged(to: .needsFirmwareUpdate, lastStatus: .sample())
        reminder.connectionChanged(to: lost, lastStatus: .sample())
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testLastFramePresentSaysRadarSawPerson() throws {
        connect()
        reminder.connectionChanged(to: lost, lastStatus: .sample(present: true))

        let n = try XCTUnwrap(notifications.scheduled.first)
        XCTAssertTrue(n.body.contains("Radar vừa thấy người"), n.body)
        XCTAssertTrue(n.body.contains("hàng ghế sau"), n.body)
        XCTAssertEqual(n.sound, .siren)
    }

    func testLastFrameAbsentDoesNotMentionRadarNorSiren() throws {
        connect()
        reminder.connectionChanged(to: lost, lastStatus: .sample(present: false))

        let n = try XCTUnwrap(notifications.scheduled.first)
        XCTAssertFalse(n.body.contains("Radar"), n.body)
        XCTAssertEqual(n.sound, .standard)
    }
}
