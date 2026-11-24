import XCTest

/// Kịch bản demo trọn vẹn trên bản Mô phỏng. Thời gian được rút ngắn bằng `-mockTimeScale`
/// vừa phải (XCUITest chờ app rảnh giữa các bước nên tỉ lệ quá lớn sẽ lỡ mất cửa sổ đếm ngược).
final class DemoFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(scale: Int) {
        app.launchArguments = ["-mockDevice", "-mockTimeScale", "\(scale)", "-mockRelative", "-uiTestReset"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Giám sát"].waitForExistence(timeout: 20), "App không vào màn chính")
    }

    private func anything(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func text(containing words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func openScenarioPicker() {
        app.tabBars.buttons["Thiết bị"].tap()
        let picker = app.buttons["scenario-picker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "Không thấy ô chọn kịch bản")
        picker.tap()
    }

    /// Chọn kịch bản. `confirm`: kiểm đã chọn được (ô chọn đổi tên hoặc báo động đã hiện);
    /// menu nuốt mất lần bấm thì chọn lại một lần, nhưng không mở lại menu khi báo động đã phủ.
    private func pickScenario(_ title: String, confirm: Bool = true,
                              file: StaticString = #filePath, line: UInt = #line) {
        let picker = app.buttons["scenario-picker"].firstMatch
        let alarm = app.buttons["alarm-acknowledge"].firstMatch
        for attempt in 1...2 {
            openScenarioPicker()
            let option = app.buttons[title].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "Không thấy kịch bản \(title)", file: file, line: line)
            option.tap()
            guard confirm else { return }
            // Mỗi lần chờ một expectation mới: XCTest không cho chờ một expectation hai lần.
            let chosen = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    alarm.exists || (picker.exists
                        && ((picker.value as? String)?.contains(title) == true || picker.label.contains(title)))
                }, object: nil)
            if XCTWaiter.wait(for: [chosen], timeout: 5) == .completed || alarm.exists { return }
            if attempt == 2 {
                XCTFail("Ô chọn không đổi sang \(title): \(picker.label) / \(String(describing: picker.value))",
                        file: file, line: line)
            }
        }
    }

    /// Nút xác nhận trên màn báo động (cửa sổ riêng phủ trên mọi thứ).
    /// Lỗi ghi ở dòng gọi kèm các chữ đang thấy trên màn để biết app đang ở đâu.
    private func waitForAlarm(_ title: String, timeout: TimeInterval,
                              file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let ack = app.buttons["alarm-acknowledge"].firstMatch
        if !ack.waitForExistence(timeout: timeout) {
            let seen = app.staticTexts.allElementsBoundByIndex.prefix(15).map { $0.label }.joined(separator: " | ")
            XCTFail("Màn báo động \(title) không hiện sau \(Int(timeout)) giây. Đang thấy: \(seen)",
                    file: file, line: line)
        }
        XCTAssertEqual(ack.label, title, file: file, line: line)
        return ack
    }

    private func assertBackOnMonitor(_ file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(app.buttons["alarm-acknowledge"].waitForExistence(timeout: 2),
                       "Màn báo động vẫn còn", file: file, line: line)
        XCTAssertTrue(app.tabBars.buttons["Giám sát"].isSelected, "Không về tab Giám sát", file: file, line: line)
        XCTAssertTrue(anything("monitor-dial").waitForExistence(timeout: 10), file: file, line: line)
    }

    /// Bật Báo người thân (học cách dùng + đồng ý) với người thân giả đã gieo sẵn.
    private func enableRelativeAlert() {
        app.tabBars.buttons["Thiết bị"].tap()
        let link = app.buttons["Người thân"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10), "Không thấy mục Người thân")
        link.tap()
        let learn = app.buttons["relative-learn"].firstMatch
        let toggle = app.switches["relative-switch"].firstMatch
        // Đã đồng ý từ trước thì màn hiện công tắc, chưa thì hiện nút Tìm hiểu.
        let either = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in learn.exists || toggle.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [either], timeout: 10), .completed, "Không thấy nút bật Báo người thân")
        if toggle.exists {
            if !toggle.isHittable { app.swipeUp() }
            if toggle.value as? String != "1" {
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            }
        } else {
            if !learn.isHittable { app.swipeUp() }
            learn.tap()
            let name = app.textFields["Tên của bạn"]
            if name.waitForExistence(timeout: 5) {
                name.tap()
                name.typeText("Bạn thử")
            }
            let consent = app.buttons["relative-consent"].firstMatch
            XCTAssertTrue(consent.waitForExistence(timeout: 5), "Không thấy nút đồng ý")
            consent.tap()
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "Không về màn Người thân sau khi bật")
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 10), .completed, "Báo người thân chưa bật")
    }

    // MARK: - Demo chính

    /// Giám sát → bật đỗ xe → báo người → xác nhận → khí nguy hiểm → tắt tiếng → Lịch sử → Nguyên lý.
    func testKichBanDemoTronVen() {
        // Tỉ lệ 3: nhịp mô phỏng thưa hơn để XCUITest còn thấy app rảnh; báo người tới sau ~12 giây
        launch(scale: 3)
        let dial = anything("monitor-dial")
        XCTAssertTrue(dial.waitForExistence(timeout: 15), "Màn Giám sát không hiện mặt đồng hồ")
        XCTAssertTrue(dial.label.contains("ppm"), "Nhãn VoiceOver đồng hồ thiếu số đo: \(dial.label)")

        // Bật đỗ xe trên Giám sát
        let park = app.switches["park-switch"].firstMatch
        XCTAssertTrue(park.waitForExistence(timeout: 10), "Không thấy công tắc Đỗ xe")
        park.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let parked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: park)
        XCTAssertEqual(XCTWaiter.wait(for: [parked], timeout: 10), .completed, "Đỗ xe không bật")

        // Người bị bỏ quên: chờ hết thời gian ân hạn rồi báo người
        pickScenario("Người bị bỏ quên")
        let checked = waitForAlarm("Đã kiểm tra xe", timeout: 90)
        let alarmDial = anything("alarm-dial")
        XCTAssertTrue(alarmDial.exists)
        XCTAssertTrue(alarmDial.label.hasPrefix("Báo động:"), "Nhãn VoiceOver màn báo động: \(alarmDial.label)")
        checked.tap()
        assertBackOnMonitor()

        // Khí nguy hiểm → Tắt tiếng 5 phút → về Giám sát, thấy đã tắt tiếng
        pickScenario("Khí nguy hiểm")
        let mute = waitForAlarm("Tắt tiếng 5 phút", timeout: 60)
        XCTAssertTrue(anything("alarm-dial").label.contains("ppm"), "Nhãn VoiceOver thiếu số đo")
        mute.tap()
        assertBackOnMonitor()
        XCTAssertTrue(text(containing: "đã tắt tiếng").waitForExistence(timeout: 10), "Không thấy trạng thái đã tắt tiếng")

        // Lịch sử có sự kiện
        app.tabBars.buttons["Lịch sử"].tap()
        XCTAssertTrue(app.staticTexts["Sự kiện"].waitForExistence(timeout: 10), "Không thấy mục Sự kiện")
        XCTAssertFalse(anything("history-no-events").exists, "Lịch sử không có sự kiện nào")

        // Nguyên lý
        app.tabBars.buttons["Nguyên lý"].tap()
        XCTAssertTrue(anything("principle-badge").waitForExistence(timeout: 10), "Không mở được Nguyên lý")
    }

    /// Báo động phải phủ lên trên cả lớp đang mở (menu chọn kịch bản), bấm tắt tiếng thì về Giám sát.
    func testKhiNguyHiemPhuLenLopDangMoVaTatTiengVeGiamSat() {
        launch(scale: 1)
        // Không chờ xác nhận ô chọn: phải mở lại menu trước khi báo động tới
        pickScenario("Khí nguy hiểm", confirm: false)
        openScenarioPicker() // mở lại menu, báo động tới sau ~3 giây khi menu đang mở
        let mute = waitForAlarm("Tắt tiếng 5 phút", timeout: 30)
        XCTAssertTrue(mute.isHittable, "Nút trên màn báo động bị lớp đang mở che")
        mute.tap()
        assertBackOnMonitor()
        XCTAssertTrue(text(containing: "đã tắt tiếng").waitForExistence(timeout: 10), "Không thấy trạng thái đã tắt tiếng")
    }

    // MARK: - Báo người thân (mục 20–21)

    func testBaoNguoiThanDemNguocHetGioThiDaBaoMoPhong() {
        launch(scale: 4) // đếm ngược 60 giây còn 15 giây
        enableRelativeAlert()

        pickScenario("Nguy cấp")
        XCTAssertTrue(app.buttons["relative-cancel"].waitForExistence(timeout: 30), "Không thấy nút Huỷ báo người thân")
        XCTAssertTrue(text(containing: "Sẽ báo người thân sau").exists, "Không thấy đếm ngược Báo người thân")
        XCTAssertTrue(text(containing: "Đã báo (mô phỏng)").waitForExistence(timeout: 60),
                      "Hết giờ mà không thấy Đã báo (mô phỏng)")
        XCTAssertFalse(app.buttons["relative-cancel"].exists, "Nút Huỷ vẫn còn sau khi đã báo")
    }

    func testHuyBaoNguoiThanThiKhongGui() {
        launch(scale: 4)
        enableRelativeAlert()

        pickScenario("Nguy cấp")
        let cancel = app.buttons["relative-cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), "Không thấy nút Huỷ báo người thân")
        cancel.tap()
        XCTAssertFalse(text(containing: "Sẽ báo người thân sau").waitForExistence(timeout: 2),
                       "Đếm ngược vẫn chạy sau khi huỷ")
        // Quá thời điểm lẽ ra đã gửi (15 giây) mà vẫn không có "Đã báo".
        XCTAssertFalse(text(containing: "Đã báo (mô phỏng)").waitForExistence(timeout: 20), "Đã gửi dù đã huỷ")
    }
}
