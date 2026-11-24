import XCTest

/// Kịch bản demo trọn vẹn trên bản Mô phỏng. Thời gian được rút ngắn bằng `-mockTimeScale`.
final class DemoFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-mockDevice", "-mockTimeScale", "20", "-mockRelative"]
    }

    private func pickScenario(_ title: String) {
        app.tabBars.buttons["Thiết bị"].tap()
        let picker = app.buttons["scenario-picker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "Không thấy ô chọn kịch bản")
        picker.tap()
        let option = app.buttons[title].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Không thấy kịch bản \(title)")
        option.tap()
    }

    /// Bật Báo người thân (đồng ý + công tắc) với người thân giả đã gieo sẵn.
    private func enableRelativeAlert() {
        app.tabBars.buttons["Thiết bị"].tap()
        let link = app.buttons["Người thân"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        let learn = app.buttons["relative-learn"].firstMatch
        if learn.waitForExistence(timeout: 5) {
            app.swipeUp()
            learn.tap()
            let name = app.textFields["Tên của bạn"]
            if name.waitForExistence(timeout: 5) {
                name.tap()
                name.typeText("Bạn thử")
            }
            let consent = app.buttons["relative-consent"].firstMatch
            XCTAssertTrue(consent.waitForExistence(timeout: 5))
            consent.tap()
        }
    }

    func testKichBanDemoTronVen() {
        app.launch()
        XCTAssertTrue(app.otherElements["monitor-dial"].waitForExistence(timeout: 15)
                      || app.staticTexts.matching(identifier: "monitor-dial").firstMatch.exists
                      || app.descendants(matching: .any)["monitor-dial"].waitForExistence(timeout: 5),
                      "Màn Giám sát không hiện mặt đồng hồ")

        // Bật đỗ xe rồi chờ tới khi báo người
        let park = app.switches["park-switch"].firstMatch
        XCTAssertTrue(park.waitForExistence(timeout: 10))
        park.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()

        // Khí nguy hiểm: màn báo động hiện kể cả khi đang mở sheet/tab khác
        pickScenario("Khí nguy hiểm")
        let alarm = app.descendants(matching: .any)["alarm-screen"]
        XCTAssertTrue(alarm.waitForExistence(timeout: 20), "Màn báo động không hiện")
        let dial = app.descendants(matching: .any)["alarm-dial"]
        XCTAssertTrue(dial.waitForExistence(timeout: 5))
        XCTAssertTrue(dial.label.contains("ppm"), "Nhãn VoiceOver thiếu số đo: \(dial.label)")
        XCTAssertTrue(dial.label.contains("Báo động"), "Nhãn VoiceOver thiếu mức báo động: \(dial.label)")

        // Tắt tiếng 5 phút: về Giám sát, thấy trạng thái đã tắt tiếng
        let ack = app.buttons["alarm-acknowledge"].firstMatch
        XCTAssertTrue(ack.waitForExistence(timeout: 5))
        XCTAssertTrue(ack.label.contains("Tắt tiếng"), "Nút: \(ack.label)")
        ack.tap()
        XCTAssertTrue(app.descendants(matching: .any)["monitor-dial"].waitForExistence(timeout: 10))
        XCTAssertFalse(alarm.exists, "Màn báo động vẫn còn sau khi tắt tiếng")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'tắt tiếng'")).firstMatch
                        .waitForExistence(timeout: 5), "Không thấy trạng thái đã tắt tiếng")

        // Lịch sử có sự kiện
        app.tabBars.buttons["Lịch sử"].tap()
        XCTAssertTrue(app.staticTexts["Sự kiện"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["history-no-events"].exists,
                       "Lịch sử không có sự kiện nào")

        // Nguyên lý
        app.tabBars.buttons["Nguyên lý"].tap()
        XCTAssertTrue(app.navigationBars["Nguyên lý"].waitForExistence(timeout: 5)
                      || app.staticTexts["Nguyên lý"].waitForExistence(timeout: 5))
    }

    func testBaoNguoiThanDemCuocHetGioVaHuy() {
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Thiết bị"].waitForExistence(timeout: 15))
        enableRelativeAlert()

        // Nguy cấp → đếm ngược → hết giờ "Đã báo (mô phỏng)"
        pickScenario("Nguy cấp")
        let countdown = app.descendants(matching: .any)["relative-countdown"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 20), "Không thấy đếm ngược Báo người thân")
        let result = app.descendants(matching: .any)["relative-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 20), "Hết giờ mà không có kết quả")
        XCTAssertTrue(result.label.contains("Đã báo (mô phỏng)"), "Kết quả: \(result.label)")
    }

    func testHuyBaoNguoiThanThiKhongGui() {
        app.launchArguments = ["-mockDevice", "-mockTimeScale", "4", "-mockRelative"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Thiết bị"].waitForExistence(timeout: 15))
        enableRelativeAlert()

        pickScenario("Nguy cấp")
        let cancel = app.buttons["relative-cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 20), "Không thấy nút Huỷ báo người thân")
        cancel.tap()
        XCTAssertFalse(app.descendants(matching: .any)["relative-countdown"].waitForExistence(timeout: 2),
                       "Đếm ngược vẫn chạy sau khi huỷ")
        let result = app.descendants(matching: .any)["relative-result"]
        if result.waitForExistence(timeout: 20) {
            XCTAssertFalse(result.label.contains("Đã báo (mô phỏng)"), "Đã gửi dù đã huỷ: \(result.label)")
        }
    }
}
