import SwiftUI
import XCTest
@testable import App

@MainActor
private final class UIBackground: BackgroundTasking {
    func begin(expiration: @escaping @MainActor () -> Void) -> Int? { 1 }
    func end(_ id: Int) {}
}

private final class OffsetClock: @unchecked Sendable {
    var offset: TimeInterval = 0
    var date: Date { Date().addingTimeInterval(offset) }
}

/// Giao diện Báo người thân (mục 16, 20, 21): đọc nhãn trợ năng của màn thật.
@MainActor
final class RelativeAlertUITests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private var secrets: MemorySecretStore!
    private var date = Date(timeIntervalSince1970: 1_700_000_000)
    private let relative = UUID()

    override func setUp() async throws {
        suite = "RelativeAlertUITests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        secrets = MemorySecretStore()
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func settings() -> RelativeAlertSettings {
        RelativeAlertSettings(
            defaults: defaults, credentials: BotCredentialsStore(store: secrets),
            makeNotifier: { platform, _ in MockRelativeNotifier(platform: platform) }, now: { self.date })
    }

    private func link(_ platform: RelativeMessage.Platform) {
        BotCredentialsStore(store: secrets).saveToken("tok", for: platform)
        BotCredentialsStore(store: secrets).saveChatID("42", for: platform, relative: relative)
    }

    private var contact: EmergencyContact { EmergencyContact(id: relative, name: "Mẹ", phone: "0901 000 001") }

    private func contactsStore() -> EmergencyContacts {
        let store = EmergencyContacts(defaults: defaults)
        store.add(name: "Mẹ", phone: "0901 000 001")
        return store
    }

    // MARK: - Tiêu chí 1

    func testCannotEnableWithoutConsentAndExplanationShowsLimits() async throws {
        let s = settings()
        XCTAssertFalse(s.setEnabled(true))
        XCTAssertFalse(s.isEnabled)
        let labels = try await labels(of: NavigationStack { RelativeExplainView(settings: s) })
        assertLimits(labels)
        XCTAssertTrue(labels.contains("Tôi hiểu và đồng ý bật"), "\(labels)")
        XCTAssertFalse(s.isEnabled, "chỉ hiện màn giải thích thì chưa bật")
        s.consent()
        XCTAssertTrue(s.setEnabled(true))
    }

    func testRelativesScreenShowsLimitsAndLearnLinkBeforeConsent() async throws {
        let s = settings()
        let labels = try await labels(of: NavigationStack { ContactsView() }
            .environment(contactsStore()).environment(s))
        assertLimits(labels)
        XCTAssertTrue(labels.contains("Tìm hiểu và bật Báo người thân"), "\(labels)")
        XCTAssertFalse(labels.contains("Bật Báo người thân"), "chưa đồng ý thì chưa có công tắc")
    }

    private func assertLimits(_ labels: [String], file: StaticString = #filePath, line: UInt = #line) {
        for text in ["Giới hạn của Báo người thân", "Cần có Telegram hoặc Zalo.",
                     "Cần nối bot cho từng người thân, và người thân phải bật thông báo cho bot.",
                     "iPhone phải còn nối với thiết bị và có mạng thì mới gửi được.",
                     "Đây là lớp nhắc thêm, không thay việc tự kiểm tra xe."] {
            XCTAssertTrue(labels.contains(text), "thiếu \"\(text)\" trong \(labels)", file: file, line: line)
        }
    }

    // MARK: - Tiêu chí 2

    private func alarmMonitor(clock: OffsetClock) -> (VehicleMonitor, RelativeAlertCoordinator) {
        let coordinator = RelativeAlertCoordinator(
            isEnabled: { true },
            recipients: { [RelativeRecipient(platform: .telegram, chatID: "t1")] },
            notifier: { _ in nil },
            resolveLocation: { .unknown },
            userName: { "An" }, userPhone: { nil },
            notifications: FakeNotifications(), background: UIBackground(),
            record: { _, _, _ in }, now: { clock.date }, sleep: { _ in })
        let monitor = VehicleMonitor(
            link: SimulatedLink(scenario: .normal, sleeper: nil),
            services: MonitorServices(notifications: FakeNotifications(), sound: FakeSound(),
                                      keepScreenOn: { _ in }, installSounds: {}),
            relativeAlerts: coordinator)
        return (monitor, coordinator)
    }

    private func alarmLabels(_ monitor: VehicleMonitor, status: DeviceStatus) async throws -> [String] {
        try await labels(of: AlarmScreen(status: status)
            .environment(monitor).environment(EmergencyContacts(defaults: defaults)))
    }

    func testForgottenPersonShowsCountdownAndCancelRemovesIt() async throws {
        let (monitor, coordinator) = alarmMonitor(clock: OffsetClock())
        let status = DeviceStatus.sample(alarm: .person, present: true)
        coordinator.update(status, simulated: true)
        let shown = try await alarmLabels(monitor, status: status)
        XCTAssertTrue(shown.contains { $0.hasPrefix("Sẽ báo người thân sau") }, "\(shown)")
        XCTAssertTrue(shown.contains("Huỷ báo người thân"), "\(shown)")

        coordinator.cancel()
        let after = try await alarmLabels(monitor, status: status)
        XCTAssertFalse(after.contains { $0.hasPrefix("Sẽ báo người thân sau") }, "\(after)")
        XCTAssertFalse(after.contains("Huỷ báo người thân"), "\(after)")
    }

    func testCountdownEndShowsSimulatedResult() async throws {
        let clock = OffsetClock()
        let (monitor, coordinator) = alarmMonitor(clock: clock)
        let status = DeviceStatus.sample(alarm: .person, present: true)
        coordinator.update(status, simulated: true)
        clock.offset = 61
        coordinator.tick()
        await coordinator.waitForDeliveries()
        let labels = try await alarmLabels(monitor, status: status)
        XCTAssertTrue(labels.contains("Đã báo (mô phỏng)"), "\(labels)")
        XCTAssertFalse(labels.contains("Huỷ báo người thân"), "\(labels)")
    }

    // MARK: - Tiêu chí 3

    private func enabledSettings() -> RelativeAlertSettings {
        let s = settings()
        s.consent()
        s.setEnabled(true)
        return s
    }

    func testLinkedRelativeIsUnconfirmedUntilTestSucceeds() async throws {
        link(.telegram)
        let s = enabledSettings()
        let before = try await relativesLabels(s)
        XCTAssertTrue(before.contains("chưa xác nhận"), "\(before)")
        XCTAssertTrue(before.contains("Gửi tin thử Telegram cho Mẹ"), "\(before)")
        XCTAssertTrue(before.contains("Bật Báo người thân"), "\(before)")

        let result = await s.sendTest(platform: .telegram, relative: relative, userName: "An",
                                      notifier: { MockRelativeNotifier(platform: $0) })
        XCTAssertEqual(result, .sent)
        let after = try await relativesLabels(s)
        XCTAssertFalse(after.contains("chưa xác nhận"), "\(after)")
        XCTAssertTrue(after.contains("đã nhận tin thử"), "\(after)")
        XCTAssertFalse(after.contains { $0.hasPrefix("Đã hơn 30 ngày") })
    }

    func testFailedTestReportsMessageAndStaysUnconfirmed() async throws {
        link(.telegram)
        let s = enabledSettings()
        let bot = MockRelativeNotifier(platform: .telegram)
        bot.sendError = .blocked
        let result = await s.sendTest(platform: .telegram, relative: relative, userName: "An", notifier: { _ in bot })
        XCTAssertEqual(result, .failed(BotError.blocked.message))
        XCTAssertFalse(BotError.blocked.message.isEmpty)
        let labels = try await relativesLabels(s)
        XCTAssertTrue(labels.contains("chưa xác nhận"), "\(labels)")
    }

    func testOldSuccessfulTestShowsResendReminder() async throws {
        link(.telegram)
        let s = enabledSettings()
        _ = await s.sendTest(platform: .telegram, relative: relative, userName: "An",
                             notifier: { MockRelativeNotifier(platform: $0) })
        date = date.addingTimeInterval(29 * 86_400)
        let fresh = try await relativesLabels(s)
        XCTAssertFalse(fresh.contains { $0.contains("30 ngày") }, "\(fresh)")
        date = date.addingTimeInterval(2 * 86_400)
        let stale = try await relativesLabels(s)
        XCTAssertTrue(stale.contains { $0.contains("30 ngày") && $0.contains("gửi lại") }, "\(stale)")
    }

    private func relativesLabels(_ s: RelativeAlertSettings) async throws -> [String] {
        // Kho danh bạ chứa đúng người thân `relative` để nối bot và gửi thử khớp id với màn Người thân
        defaults.set(try JSONEncoder().encode([contact]), forKey: EmergencyContacts.storageKey)
        let store = EmergencyContacts(defaults: defaults)
        XCTAssertEqual(store.contacts.map(\.id), [relative])
        return try await labels(of: NavigationStack { ContactsView() }.environment(store).environment(s))
    }

    // MARK: - Tiêu chí 4

    func testTelegramLinkScreenShowsStartLinkAndQR() async throws {
        BotCredentialsStore(store: secrets).saveToken("tok", for: .telegram)
        let s = settings()
        let labels = try await labels(of: NavigationStack {
            RelativeLinkView(model: s.linkModel(.telegram, relative: relative), relativeName: "Mẹ")
        })
        XCTAssertTrue(labels.contains { $0.contains("t.me/bot_thu?start=") }, "\(labels)")
        XCTAssertTrue(labels.contains("Mã QR mở bot Telegram"), "\(labels)")
    }

    func testZaloLinkScreenShowsBigCodeAndTypeInstructions() async throws {
        BotCredentialsStore(store: secrets).saveToken("tok", for: .zalo)
        let s = settings()
        let labels = try await labels(of: NavigationStack {
            RelativeLinkView(model: s.linkModel(.zalo, relative: relative), relativeName: "Mẹ")
        })
        let code = try XCTUnwrap(labels.first { $0.hasPrefix("Mã nối ") && $0.count == "Mã nối ".count + 6 }, "\(labels)")
        XCTAssertFalse(code.dropFirst("Mã nối ".count).isEmpty)
        XCTAssertTrue(labels.contains { $0.hasPrefix("Gõ đúng 6 ký tự này vào bot") }, "\(labels)")
        XCTAssertTrue(labels.contains("Mã QR mở bot Zalo"), "\(labels)")
    }

    func testRemoveBotButtonShownAndRemovalClearsLinks() async throws {
        link(.telegram)
        let s = enabledSettings()
        let labels = try await relativesLabels(s)
        XCTAssertTrue(labels.contains("Gỡ bot Telegram"), "\(labels)")
        XCTAssertFalse(labels.contains("Gỡ bot Zalo"), "\(labels)")
        s.removeBot(.telegram)
        XCTAssertFalse(s.hasBot(.telegram))
        let after = try await relativesLabels(s)
        XCTAssertFalse(after.contains("Gỡ bot Telegram"), "\(after)")
    }

    func testRemoveBotAsksConfirmationBeforeDeleting() async throws {
        link(.telegram)
        let s = enabledSettings()
        XCTAssertNil(s.pendingRemoval)

        // Bấm Gỡ bot: chỉ mở hộp hỏi, token và người thân đã nối còn nguyên
        s.requestRemoveBot(.telegram)
        XCTAssertEqual(s.pendingRemoval, .telegram)
        XCTAssertTrue(s.hasBot(.telegram))
        XCTAssertTrue(s.isLinked(.telegram, relative: relative))
        let asking = try await relativesLabels(s)
        XCTAssertTrue(asking.contains("Gỡ bot Telegram"), "\(asking)")

        // Chọn "Không gỡ": không xoá gì
        s.cancelRemoveBot()
        XCTAssertNil(s.pendingRemoval)
        XCTAssertTrue(s.hasBot(.telegram))

        // Xác nhận mà không có yêu cầu nào đang chờ: không xoá gì
        s.confirmRemoveBot()
        XCTAssertTrue(s.hasBot(.telegram))

        // Bấm lại rồi xác nhận: lúc này mới xoá
        s.requestRemoveBot(.telegram)
        s.confirmRemoveBot()
        XCTAssertNil(s.pendingRemoval)
        XCTAssertFalse(s.hasBot(.telegram))
        XCTAssertFalse(s.isLinked(.telegram, relative: relative))
        let after = try await relativesLabels(s)
        XCTAssertFalse(after.contains("Gỡ bot Telegram"), "\(after)")
    }

    func testSendTestButtonResultText() {
        typealias Result = RelativeAlertSettings.TestResult
        XCTAssertEqual(Result.sent.text(platformName: "Telegram"), "Đã gửi tin thử qua Telegram.")
        XCTAssertEqual(Result.sent.text(platformName: "Zalo"), "Đã gửi tin thử qua Zalo.")
        XCTAssertEqual(Result.failed("Người thân đã chặn bot.").text(platformName: "Zalo"), "Người thân đã chặn bot.")
    }

    // MARK: - Đọc cây trợ năng

    private func labels(of view: some View) async throws -> [String] {
        // SwiftUI chỉ dựng cây trợ năng khi có công nghệ trợ năng bật; chỉ test mới gọi hàm này
        let library = try XCTUnwrap(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let symbol = try XCTUnwrap(dlsym(library, "_AXSSetAutomationEnabled"))
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
        defer { unsafeBitCast(symbol, to: SetEnabled.self)(0) }

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await Task.sleep(for: .milliseconds(300))
        return Self.labels(in: window)
    }

    private static func labels(in object: NSObject) -> [String] {
        if object.isAccessibilityElement { return [object.accessibilityLabel ?? ""] }
        if let elements = object.accessibilityElements as? [NSObject] {
            return elements.flatMap(labels(in:))
        }
        let count = object.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }.flatMap(labels(in:))
        }
        return (object as? UIView)?.subviews.flatMap(labels(in:)) ?? []
    }
}
