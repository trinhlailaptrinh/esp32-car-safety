import XCTest
@testable import App

// Code của App mặc định chạy trên MainActor (SWIFT_DEFAULT_ACTOR_ISOLATION), nên lớp test cũng vậy
@MainActor
final class AppTests: XCTestCase {
    func testAlarmLevelsAreOrderedBySeverity() {
        XCTAssertLessThan(AlarmType.gasWarn, AlarmType.person)
        XCTAssertLessThan(AlarmType.gasDanger, AlarmType.critical)
    }
}
