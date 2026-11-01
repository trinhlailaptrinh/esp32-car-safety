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
        show(RootTabView().environment(monitor))
        try await capture("1_home")

        monitor.runScenario(.gasRising)  // nạp lịch sử mẫu của kịch bản, chỉ vào nguồn mô phỏng
        show(HistoryView().environment(monitor))
        try await capture("2_history")

        let principle = VehicleMonitor(link: SimulatedLink(scenario: .forgottenPerson))
        principle.start()
        show(PrincipleView().environment(principle))
        try await capture("3_principle")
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
