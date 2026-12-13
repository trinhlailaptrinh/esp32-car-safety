import XCTest
@testable import App

@MainActor
final class RelativeAlertSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private var secrets: MemorySecretStore!
    private var date = Date(timeIntervalSince1970: 1_700_000_000)
    private let relative = UUID()

    override func setUp() async throws {
        suite = "RelativeAlertSettingsTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        secrets = MemorySecretStore()
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func settings() -> RelativeAlertSettings {
        RelativeAlertSettings(defaults: defaults, credentials: BotCredentialsStore(store: secrets), now: { self.date })
    }

    // MARK: - Quyền vị trí

    func testEnablingAsksForLocationPermission() {
        var asks = 0
        let s = RelativeAlertSettings(defaults: defaults, credentials: BotCredentialsStore(store: secrets),
                                      requestLocation: { asks += 1 })
        XCTAssertFalse(s.setEnabled(true), "chưa đồng ý thì không bật")
        XCTAssertEqual(asks, 0)
        s.consent()
        XCTAssertTrue(s.setEnabled(true))
        XCTAssertEqual(asks, 1)
        s.setEnabled(false)
        XCTAssertEqual(asks, 1, "tắt thì không xin quyền")
    }

    func testOpeningAppWithFeatureOnAsksForLocationPermission() {
        defaults.set(true, forKey: RelativeAlertSettings.consentKey)
        defaults.set(true, forKey: ParkingLocator.enabledKey)
        var asks = 0
        _ = RelativeAlertSettings(defaults: defaults, credentials: BotCredentialsStore(store: secrets),
                                  requestLocation: { asks += 1 })
        XCTAssertEqual(asks, 1)

        defaults.set(false, forKey: ParkingLocator.enabledKey)
        var asksOff = 0
        _ = RelativeAlertSettings(defaults: defaults, credentials: BotCredentialsStore(store: secrets),
                                  requestLocation: { asksOff += 1 })
        XCTAssertEqual(asksOff, 0, "tính năng tắt thì không xin")
    }

    private func link(_ platform: RelativeMessage.Platform = .telegram) {
        BotCredentialsStore(store: secrets).saveChatID("42", for: platform, relative: relative)
        BotCredentialsStore(store: secrets).saveToken("tok", for: platform)
    }

    func testCannotEnableBeforeConsent() {
        let s = settings()
        XCTAssertFalse(s.setEnabled(true))
        XCTAssertFalse(s.isEnabled)
        XCTAssertFalse(defaults.bool(forKey: ParkingLocator.enabledKey))
        s.consent()
        XCTAssertTrue(s.setEnabled(true))
        XCTAssertTrue(defaults.bool(forKey: ParkingLocator.enabledKey))
        XCTAssertTrue(settings().hasConsented, "đồng ý được lưu")
        XCTAssertTrue(s.setEnabled(false))
        XCTAssertFalse(defaults.bool(forKey: ParkingLocator.enabledKey))
    }

    func testLinkedButNeverTestedIsUnconfirmed() {
        link()
        let s = settings()
        XCTAssertTrue(s.isUnconfirmed(.telegram, relative: relative))
        XCTAssertFalse(s.isUnconfirmed(.zalo, relative: relative), "chưa nối Zalo thì không có nhãn")
        XCTAssertFalse(s.needsTestReminder(relatives: [relative]), "chưa từng thử: nhãn, không phải nhắc 30 ngày")
    }

    func testSuccessfulTestConfirmsAndSurvivesRestart() async {
        link()
        let s = settings()
        let mock = MockRelativeNotifier(platform: .telegram)
        let result = await s.sendTest(platform: .telegram, relative: relative, userName: "An") { _ in mock }
        XCTAssertEqual(result, .sent)
        XCTAssertEqual(mock.sent.count, 1)
        XCTAssertEqual(mock.sent.first?.chatID, "42")
        XCTAssertFalse(s.isUnconfirmed(.telegram, relative: relative))
        XCTAssertFalse(settings().isUnconfirmed(.telegram, relative: relative))
    }

    func testFailedTestStaysUnconfirmedAndExplains() async {
        link()
        let s = settings()
        let mock = MockRelativeNotifier(platform: .telegram)
        mock.sendError = .blocked
        let result = await s.sendTest(platform: .telegram, relative: relative, userName: "An") { _ in mock }
        XCTAssertEqual(result, .failed(BotError.blocked.message))
        XCTAssertTrue(s.isUnconfirmed(.telegram, relative: relative))
    }

    func testReminderAfterThirtyDaysOnly() async {
        link()
        let s = settings()
        _ = await s.sendTest(platform: .telegram, relative: relative, userName: "An") { _ in MockRelativeNotifier() }
        date = date.addingTimeInterval(30 * 86_400)
        XCTAssertFalse(s.needsTestReminder(relatives: [relative]), "đúng 30 ngày chưa quá")
        date = date.addingTimeInterval(60)
        XCTAssertTrue(s.needsTestReminder(relatives: [relative]))
    }

    func testRemoveBotClearsLinksAndConfirmations() async {
        link()
        let s = settings()
        _ = await s.sendTest(platform: .telegram, relative: relative, userName: "An") { _ in MockRelativeNotifier() }
        s.removeBot(.telegram)
        XCTAssertFalse(s.hasBot(.telegram))
        XCTAssertFalse(s.isLinked(.telegram, relative: relative))
        XCTAssertNil(s.lastSuccessfulTest(.telegram, relative: relative))
    }

    func testTestWithoutLinkFailsWithoutSending() async {
        let mock = MockRelativeNotifier()
        let result = await settings().sendTest(platform: .telegram, relative: relative, userName: "An") { _ in mock }
        XCTAssertEqual(result, .failed("Người thân này chưa nối với bot."))
        XCTAssertTrue(mock.sent.isEmpty)
    }

    func testQRCodeImageIsMadeForLinkAndNotForEmptyText() {
        let image = QRCode.image(for: "https://t.me/bot_thu?start=ABC234")
        XCTAssertNotNil(image)
        XCTAssertGreaterThan(image?.size.width ?? 0, 50)
        XCTAssertNil(QRCode.image(for: ""))
    }

    // MARK: - Model nối

    private func model(_ platform: RelativeMessage.Platform, _ mock: MockRelativeNotifier) -> RelativeLinkModel {
        RelativeLinkModel(platform: platform, relative: relative, credentials: BotCredentialsStore(store: secrets),
                          makeNotifier: { _, _ in mock }, userName: { "An" }, now: { self.date })
    }

    func testTelegramLinkingShowsStartLinkThenLinksOnCode() async throws {
        let mock = MockRelativeNotifier(platform: .telegram)
        let m = model(.telegram, mock)
        XCTAssertEqual(m.phase, .needsToken)
        await m.submit(token: " tok ")
        guard case let .waiting(code, link, _) = m.phase else { return XCTFail("phase \(m.phase)") }
        XCTAssertEqual(code.count, 6)
        XCTAssertEqual(link?.absoluteString, "https://t.me/bot_thu?start=\(code)")
        XCTAssertEqual(BotCredentialsStore(store: secrets).token(.telegram), "tok")

        mock.pending = [BotUpdate(updateID: 1, chatID: "99", name: "Mẹ", text: "/start \(code)")]
        await m.poll()
        XCTAssertEqual(m.phase, .linked(name: "Mẹ"))
        XCTAssertEqual(BotCredentialsStore(store: secrets).chatID(.telegram, relative: relative), "99")
    }

    func testZaloLinkingShowsBotLinkAndCodeToType() async {
        let mock = MockRelativeNotifier(platform: .zalo)
        mock.identity = BotIdentity(id: "777", name: "Bot Zalo", username: nil)
        let m = model(.zalo, mock)
        await m.submit(token: "tok")
        guard case let .waiting(code, link, name) = m.phase else { return XCTFail("phase \(m.phase)") }
        XCTAssertEqual(link?.absoluteString, "https://zalo.me/777")
        XCTAssertEqual(name, "Bot Zalo")
        XCTAssertEqual(code.count, 6)
    }

    func testBadTokenIsNotSavedAndExplained() async {
        struct Bad: Error {}
        let mock = MockRelativeNotifier()
        let m = RelativeLinkModel(platform: .telegram, relative: relative, credentials: BotCredentialsStore(store: secrets),
                                  makeNotifier: { _, _ in FailingNotifier() }, userName: { "" })
        await m.submit(token: "sai")
        XCTAssertEqual(m.phase, .failed(BotError.invalidToken.message))
        XCTAssertNil(BotCredentialsStore(store: secrets).token(.telegram))
        _ = mock
        await m.submit(token: "   ")
        XCTAssertEqual(m.phase, .failed("Hãy dán token của bot."))
    }

    func testExpiredCodeAsksForNewOne() async {
        let m = model(.telegram, MockRelativeNotifier())
        await m.submit(token: "tok")
        date = date.addingTimeInterval(601)
        await m.poll()
        XCTAssertEqual(m.phase, .failed("Mã nối đã hết hạn sau 10 phút. Hãy tạo mã mới."))
    }
}

private struct FailingNotifier: RelativeNotifier {
    let platform = RelativeMessage.Platform.telegram
    func checkToken() async throws -> BotIdentity { throw BotError.invalidToken }
    func send(text: String, location: RelativeMessage.Coordinate?, chatID: String) async throws {}
    func fetchUpdates(after offset: Int?) async throws -> [BotUpdate] { [] }
}
