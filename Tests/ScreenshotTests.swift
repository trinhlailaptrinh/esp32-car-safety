import SwiftUI
import XCTest
@testable import App

/// Dựng từng màn hình với dữ liệu mẫu để chụp ảnh App Store (ADR 0028 của Xưởng App).
/// Chỉ chạy qua `scripts/screenshots.sh` (đặt SCREENSHOT_DIR); test thường thì bỏ qua.
/// Bắt tay với script: test ghi `<tên>.ready` khi màn hình sẵn sàng, script chụp bằng simctl rồi ghi `<tên>.done`.
/// Thêm màn hình: dựng view với dữ liệu mẫu đẹp, gọi `show(...)` rồi `capture("<số>_<tên>")`; 3–10 ảnh.
@MainActor
final class ScreenshotTests: XCTestCase {
    private var dir: URL!

    func testCaptureScreens() async throws {
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else {
            throw XCTSkip("Chỉ chạy qua scripts/screenshots.sh")
        }
        dir = URL(fileURLWithPath: path)
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first)

        func show(_ view: some View) {
            window.rootViewController = UIHostingController(rootView: view)
        }

        let monitor = VehicleMonitor(link: SimulatedLink())  // như chạy `-mockDevice`
        monitor.start()
        // Bộ nhớ riêng để ảnh chụp không đụng danh sách thật, và có sẵn dữ liệu mẫu
        let suite = "screenshots.contacts"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let contacts = EmergencyContacts(defaults: defaults)
        contacts.add(name: "Mẹ", phone: "0900 000 001")
        contacts.add(name: "Bố", phone: "0900 000 002")

        show(RootTabView().environment(monitor).environment(contacts))
        try await capture("1_home")

        monitor.runScenario(.gasRising)  // nạp lịch sử mẫu của kịch bản, chỉ vào nguồn mô phỏng
        show(HistoryView().environment(monitor))
        try await capture("2_history")

        var critical = DeviceStatus.sample(alarm: .critical, placeHome: false)
        critical.coPpm = 240
        critical.flammablePpm = 900
        show(AlarmScreen(status: critical).environment(monitor).environment(contacts))
        try await capture("3_alarm")

        show(NavigationStack { ContactsView() }.environment(contacts))
        try await capture("4_contacts")

        let principle = VehicleMonitor(link: SimulatedLink(scenario: .forgottenPerson))
        principle.start()
        show(PrincipleView().environment(principle))
        try await capture("5_principle")

        show(DeviceView().environment(monitor).environment(contacts))
        try await capture("6_device")

        show(NavigationStack { CalibrationView(monitor: monitor) }.environment(monitor))
        try await capture("7_calibration")

        // Bước nối của Bắt đầu lần đầu: chưa nối gì và không dò, hiện mã ghép đôi
        let unpaired = VehicleMonitor(link: NoDeviceLink())
        let onboarding = OnboardingFlow(monitor: unpaired, contacts: contacts, permissions: FakePermissions(),
                                        defaults: defaults)
        await onboarding.perform(.proceed)
        await onboarding.perform(.askPermissions)
        await onboarding.perform(.proceed)
        show(OnboardingView(flow: onboarding).environment(unpaired).environment(contacts))
        try await capture("8_onboarding")
    }

    private func capture(_ name: String) async throws {
        try await Task.sleep(for: .seconds(2))  // chờ hoạt ảnh, ảnh tải xong
        let ready = dir.appending(path: "\(name).ready")
        let done = dir.appending(path: "\(name).done")
        try Data().write(to: ready)
        for _ in 0..<300 {
            if FileManager.default.fileExists(atPath: done.path) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Script không chụp \(name) sau 30 giây")
    }
}
