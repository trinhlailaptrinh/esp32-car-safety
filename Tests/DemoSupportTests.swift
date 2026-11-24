import XCTest
@testable import App

/// Hỗ trợ kịch bản demo (T26): rút ngắn thời gian mô phỏng, người thân giả, nhãn VoiceOver.
@MainActor
final class DemoSupportTests: XCTestCase {
    // MARK: - Rút ngắn thời gian

    func testTimeScaleMacDinhLaMot() {
        XCTAssertEqual(DeviceLinkFactory.timeScale(arguments: ["-mockDevice"], environment: [:]), 1)
    }

    func testTimeScaleDocThamSoKhiMoPhong() {
        XCTAssertEqual(DeviceLinkFactory.timeScale(arguments: ["-mockDevice", "-mockTimeScale", "20"],
                                                   environment: [:]), 20)
        XCTAssertEqual(DeviceLinkFactory.timeScale(arguments: ["-mockDevice"],
                                                   environment: ["MOCK_TIME_SCALE": "5"]), 5)
    }

    func testTimeScaleKhongCoHieuLucKhiKhongMoPhong() {
        XCTAssertEqual(DeviceLinkFactory.timeScale(arguments: ["-mockTimeScale", "20"], environment: [:]), 1)
    }

    func testTimeScaleBoGiaTriXau() {
        for bad in ["0", "-3", "abc", "", "0.5", "nan"] {
            XCTAssertEqual(DeviceLinkFactory.timeScale(arguments: ["-mockDevice", "-mockTimeScale", bad],
                                                       environment: [:]), 1, "giá trị \(bad)")
        }
        XCTAssertEqual(DeviceLinkFactory.timeScale(arguments: ["-mockDevice", "-mockTimeScale", "100000"],
                                                   environment: [:]), 100)
    }

    func testWantsMockRelativeChiKhiMoPhong() {
        XCTAssertTrue(DeviceLinkFactory.wantsMockRelative(arguments: ["-mockDevice", "-mockRelative"], environment: [:]))
        XCTAssertTrue(DeviceLinkFactory.wantsMockRelative(arguments: ["-mockDevice"],
                                                          environment: ["MOCK_RELATIVE": "1"]))
        XCTAssertFalse(DeviceLinkFactory.wantsMockRelative(arguments: ["-mockDevice"], environment: [:]))
        XCTAssertFalse(DeviceLinkFactory.wantsMockRelative(arguments: ["-mockRelative"], environment: [:]))
    }

    // MARK: - Người thân giả

    func testGieoNguoiThanGiaCoTokenVaChatID() throws {
        let suite = "DemoSupportTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let contacts = EmergencyContacts(defaults: defaults)
        let credentials = BotCredentialsStore(store: MemorySecretStore())

        let id = try XCTUnwrap(MockRelativeSeed.apply(contacts: contacts, credentials: credentials))
        XCTAssertEqual(contacts.contacts.count, 1)
        XCTAssertEqual(contacts.contacts.first?.name, MockRelativeSeed.name)
        XCTAssertNotNil(credentials.token(.telegram))
        XCTAssertNotNil(credentials.chatID(.telegram, relative: id))

        MockRelativeSeed.apply(contacts: contacts, credentials: credentials)
        XCTAssertEqual(contacts.contacts.count, 1, "Gieo lần hai không được thêm trùng")
    }

    func testWantsUITestResetChiKhiMoPhong() {
        XCTAssertTrue(DeviceLinkFactory.wantsUITestReset(arguments: ["-mockDevice", "-uiTestReset"], environment: [:]))
        XCTAssertTrue(DeviceLinkFactory.wantsUITestReset(arguments: ["-mockDevice"], environment: ["UI_TEST_RESET": "1"]))
        XCTAssertFalse(DeviceLinkFactory.wantsUITestReset(arguments: ["-mockDevice"], environment: [:]))
        XCTAssertFalse(DeviceLinkFactory.wantsUITestReset(arguments: ["-uiTestReset"], environment: [:]),
                       "Không được xoá dữ liệu thật khi không mô phỏng")
    }

    func testUITestResetXoaTrangThaiBaoNguoiThanVaNguoiThanGia() throws {
        let suite = "DemoSupportTests-reset-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let contacts = EmergencyContacts(defaults: defaults)
        let credentials = BotCredentialsStore(store: MemorySecretStore())
        contacts.add(name: "Bố", phone: "0911111111")
        let fake = try XCTUnwrap(MockRelativeSeed.apply(contacts: contacts, credentials: credentials))
        let settings = RelativeAlertSettings(defaults: defaults, credentials: credentials)
        settings.consent()
        settings.setEnabled(true)
        settings.setUserName("Bạn thử")
        defaults.set("0922222222", forKey: RelativeAlertCoordinator.userPhoneKey)
        defaults.set(["telegram.x": 1.0], forKey: RelativeAlertSettings.confirmationsKey)

        MockRelativeSeed.resetForUITests(defaults: defaults, contacts: contacts, credentials: credentials)

        XCTAssertFalse(defaults.bool(forKey: RelativeAlertSettings.consentKey), "Còn đồng ý cũ")
        XCTAssertFalse(defaults.bool(forKey: ParkingLocator.enabledKey), "Báo người thân vẫn bật")
        XCTAssertNil(defaults.string(forKey: RelativeAlertCoordinator.userNameKey), "Còn tên người dùng")
        XCTAssertNil(defaults.string(forKey: RelativeAlertCoordinator.userPhoneKey))
        XCTAssertNil(defaults.object(forKey: RelativeAlertSettings.confirmationsKey), "Còn xác nhận gửi thử")
        XCTAssertFalse(contacts.contacts.contains { $0.phone == MockRelativeSeed.phone }, "Còn người thân giả cũ")
        XCTAssertNil(credentials.chatID(.telegram, relative: fake))
        XCTAssertNil(credentials.token(.telegram), "Còn token bot giả")
        XCTAssertEqual(contacts.contacts.map(\.phone), ["0911111111"], "Không được xoá người thân thật")
        XCTAssertFalse(RelativeAlertSettings(defaults: defaults, credentials: credentials).hasConsented, "Màn phải hiện lại nút Tìm hiểu")

        // Gieo lại sau khi xoá: người thân giả mới vẫn có bot giả.
        let again = try XCTUnwrap(MockRelativeSeed.apply(contacts: contacts, credentials: credentials))
        XCTAssertNotNil(credentials.chatID(.telegram, relative: again))
    }

    // MARK: - Nhãn VoiceOver

    func testNhanDongHoDocSoDoVaMucBaoDong() {
        var status = DeviceStatus.sample()
        status.coPpm = 120
        status.flammablePpm = 800
        let summary = MonitorSummary(status: status, connection: .connected, isSimulated: true, lastUpdate: Date())
        let label = GaugeDial.spokenLabel(for: summary)
        XCTAssertTrue(label.contains("CO ước lượng 120 ppm"), label)
        XCTAssertTrue(label.contains("khí cháy ước lượng 800 ppm"), label)
        XCTAssertTrue(label.contains(summary.title), label)
    }

    func testNhanDongHoKhiChuaCoSoDo() {
        let summary = MonitorSummary(status: nil, connection: .connecting, isSimulated: false, lastUpdate: nil)
        XCTAssertTrue(GaugeDial.spokenLabel(for: summary).contains("Chưa có số đo"))
    }

    func testNhanManBaoDongDocSoDoVaMuc() {
        var status = DeviceStatus.sample(alarm: .gasDanger)
        status.coPpm = 250
        status.flammablePpm = 1500
        let label = AlarmScreen.spokenLabel(book: status.playbook, status: status)
        XCTAssertTrue(label.hasPrefix("Báo động:"), label)
        XCTAssertTrue(label.contains("250 ppm"), label)
        XCTAssertTrue(label.contains("ước lượng"), label)
    }

    // MARK: - Về Giám sát sau khi xác nhận

    func testBamXacNhanTangDemDeVeGiamSat() {
        let monitor = VehicleMonitor(link: SimulatedLink(scenario: .gasDanger, sleeper: nil),
                                     services: MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                                               keepScreenOn: { _ in }, installSounds: {}))
        XCTAssertEqual(monitor.acknowledgeCount, 0)
        monitor.acknowledge()
        monitor.acknowledge()
        XCTAssertEqual(monitor.acknowledgeCount, 2, "Mỗi lần bấm phải báo để khung tab về Giám sát")
    }

    func testNhanManBaoDongKhongSoDoVanCoMuc() {
        let status = DeviceStatus.sample(alarm: .person)
        let label = AlarmScreen.spokenLabel(book: status.playbook, status: status)
        XCTAssertTrue(label.hasPrefix("Báo động:"), label)
        XCTAssertFalse(label.isEmpty)
    }
}
