import XCTest
@testable import App

final class RelativeMessageTests: XCTestCase {
    private let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    // 2026-11-01 07:05 UTC = 14:05 giờ Việt Nam
    private let t = Date(timeIntervalSince1970: 1_793_516_700)
    private let here = RelativeMessage.Coordinate(latitude: 10.77, longitude: 106.70)

    private func alert(name: String = "Lan", place: RelativeMessage.Place? = nil, phone: String? = nil,
                       platform: RelativeMessage.Platform = .telegram) -> String {
        RelativeMessage.alert(platform: platform, userName: name, alarm: .person, at: t, ppm: nil,
                              place: place ?? .current(here), phone: phone, timeZone: tz)
    }

    func testForgottenPersonMessageHasNameTimeMapsAndCallback() {
        let m = alert()
        XCTAssertTrue(m.contains("NGƯỜI BỊ BỎ QUÊN"))
        XCTAssertTrue(m.contains("xe của Lan lúc 14:05"))
        XCTAssertTrue(m.contains("https://maps.apple.com/?ll=10.77000,106.70000"))
        XCTAssertTrue(m.contains("google.com/maps?q=10.77000,106.70000"))
        XCTAssertTrue(m.contains("Hãy gọi Lan ngay"))
    }

    func testParkedPlaceShowsRecordedTimeAndUnknownSaysSo() {
        let parkedAt = t.addingTimeInterval(-3600) // 13:05
        let p = alert(place: .parked(here, recordedAt: parkedAt))
        XCTAssertTrue(p.contains("ghi lúc 13:05"))
        XCTAssertTrue(p.contains("maps.apple.com"))
        let u = alert(place: .unknown)
        XCTAssertTrue(u.contains("không xác định được vị trí"))
        XCTAssertFalse(u.contains("maps.apple.com"))
    }

    func testPhoneIncludedOnlyWhenGiven() {
        XCTAssertTrue(alert(phone: "0901 234 567").contains("0901 234 567"))
        XCTAssertFalse(alert(phone: nil).contains("Số của"))
        XCTAssertFalse(alert(phone: "  ").contains("Số của"))
    }

    func testLongNameSpecialCharsAndEmojiStayWithinLimits() {
        let special = "Nguyễn Thị Ánh_*[x](y)<b>&\"👨‍👩‍👧"
        let m = alert(name: special)
        XCTAssertTrue(m.contains(special))
        XCTAssertFalse(m.contains("\\"))
        XCTAssertFalse(m.contains("&amp;"))
        let huge = String(repeating: "Trần Văn Ê👨‍👩‍👧", count: 2000)
        for platform in [RelativeMessage.Platform.telegram, .zalo] {
            let long = alert(name: huge, phone: String(repeating: "9", count: 5000), platform: platform)
            XCTAssertLessThanOrEqual(long.utf16.count, platform.maxLength)
            XCTAssertTrue(long.contains("maps.apple.com"))
        }
        XCTAssertEqual(RelativeMessage.Platform.telegram.maxLength, 4096)
        XCTAssertEqual(RelativeMessage.Platform.zalo.maxLength, 2000)
    }

    func testTestMessageInvitesRelativesToEnableNotifications() {
        let m = RelativeMessage.test(platform: .zalo, userName: "Lan")
        XCTAssertTrue(m.contains("tin thử"))
        XCTAssertTrue(m.contains("bật thông báo"))
        XCTAssertTrue(m.contains("Lan"))
    }
}
