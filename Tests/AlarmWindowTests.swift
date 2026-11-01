import SwiftUI
import XCTest
@testable import App

/// Tiêu chí 3 và 4: màn báo động chiếm màn hình trong mọi hoàn cảnh, bấm xác nhận thì đóng.
@MainActor
final class AlarmWindowTests: XCTestCase {
    private var base: UIWindow!
    private var scene: UIWindowScene!
    private var link: SimulatedLink!
    private var monitor: VehicleMonitor!

    override func setUp() async throws {
        scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        UserDefaults.standard.removeObject(forKey: EmergencyContacts.storageKey)
        link = SimulatedLink(scenario: .normal, sleeper: nil)
        monitor = VehicleMonitor(link: link, services: MonitorServices(
            notifications: FakeNotifications(), sound: FakeSound(), keepScreenOn: { _ in }, installSounds: {}))
        monitor.start()
        await waitUntil { self.monitor.status != nil }

        base = UIWindow(windowScene: scene)
        base.rootViewController = UIHostingController(
            rootView: RootTabView().environment(monitor).environment(EmergencyContacts(defaults: .standard)))
        base.makeKeyAndVisible()
    }

    override func tearDown() async throws {
        monitor.runScenario(.normal)
        monitor.stop()
        base.rootViewController?.dismiss(animated: false)
        base.rootViewController = nil
        base.isHidden = true
        base = nil
    }

    private func waitUntil(timeout: Duration = .seconds(3), _ condition: () -> Bool,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = ContinuousClock.now + timeout
        while !condition() && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition(), "chờ quá lâu", file: file, line: line)
    }

    private var alarmWindow: UIWindow? {
        scene.windows.first { $0.windowLevel == AlarmWindowController.level && !$0.isHidden }
    }

    private func presentOnBase(_ controller: UIViewController) async throws {
        let root = try XCTUnwrap(base.rootViewController)
        root.present(controller, animated: false)
        await waitUntil { root.presentedViewController === controller }
    }

    private func raiseCritical() async {
        monitor.runScenario(.critical)
        link.advance(seconds: 5)
        await waitUntil { self.monitor.status?.alarm == .critical }
    }

    func testCriticalScenarioShowsAlarmAndAcknowledgeCloses() async {
        XCTAssertNil(alarmWindow)
        await raiseCritical()
        await waitUntil { self.alarmWindow != nil }

        monitor.acknowledge()
        await waitUntil { self.monitor.status?.silenced == true }
        XCTAssertEqual(monitor.status?.alarm, .gasDanger, "khí còn đó, chỉ tắt tiếng")
        XCTAssertFalse(monitor.showsAlarmScreen)
        await waitUntil { self.alarmWindow == nil }
    }

    func testAlarmCoversAnOpenSheet() async throws {
        let sheet = UIViewController()
        try await presentOnBase(sheet)

        await raiseCritical()
        await waitUntil { self.alarmWindow != nil }

        let window = try XCTUnwrap(alarmWindow)
        XCTAssertGreaterThan(window.windowLevel, base.windowLevel)
        XCTAssertGreaterThan(window.windowLevel, .alert, "phải đè cả hộp thoại hệ thống của app")
        XCTAssertTrue(window.isKeyWindow, "nút bấm trên màn báo động phải nhận được chạm")
        XCTAssertEqual(window.bounds, scene.screen.bounds)
        XCTAssertNotNil(sheet.presentingViewController, "không đóng thứ người dùng đang mở")
    }

    func testAlarmCoversAConfirmationDialog() async throws {
        let dialog = UIAlertController(title: "Hiệu chuẩn?", message: nil, preferredStyle: .alert)
        try await presentOnBase(dialog)

        await raiseCritical()
        await waitUntil { self.alarmWindow != nil }
        XCTAssertTrue(try XCTUnwrap(alarmWindow).isKeyWindow)
    }

    func testClosingAlarmGivesTouchesBackToTheSheet() async throws {
        try await presentOnBase(UIViewController())
        await raiseCritical()
        await waitUntil { self.alarmWindow != nil }

        monitor.acknowledge()
        await waitUntil { self.alarmWindow == nil }
        XCTAssertTrue(base.isKeyWindow)
        XCTAssertNotNil(base.rootViewController?.presentedViewController)
    }

    func testAlarmClosesByItselfWhenDangerEnds() async {
        monitor.runScenario(.gasDanger)
        link.advance(seconds: 3)
        await waitUntil { self.alarmWindow != nil }

        monitor.runScenario(.normal)
        await waitUntil { self.alarmWindow == nil }
    }
}
