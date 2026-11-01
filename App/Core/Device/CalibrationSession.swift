import Foundation

/// Nối `CalibrationFlow` với thiết bị qua `VehicleMonitor`: chụp nhật ký, gửi lệnh 5, đọc kết quả.
@MainActor
@Observable
final class CalibrationSession {
    private(set) var flow = CalibrationFlow()
    /// Lỗi trước khi đo (chưa đọc được nhật ký): lời thường, người dùng bấm thử lại.
    private(set) var message: String?

    private let monitor: VehicleMonitor
    private let now: () -> Double
    private var readingLog = false

    init(monitor: VehicleMonitor, now: @escaping () -> Double = { Date.now.timeIntervalSince1970 }) {
        self.monitor = monitor
        self.now = now
    }

    var blocker: CalibrationFlow.Blocker? {
        CalibrationFlow.blocker(for: monitor.status, connected: monitor.connection == .connected)
    }

    func confirmVentilated() { flow.confirmVentilated() }

    func run() async {
        message = nil
        guard blocker == nil else { return }
        let log: EventLog
        do { log = try await monitor.readLog() } catch {
            message = "Chưa đọc được nhật ký của thiết bị nên chưa đo. Chưa có gì được lưu. Hãy thử lại."
            return
        }
        guard flow.begin(status: monitor.status, connected: monitor.connection == .connected,
                         log: log, now: now()) else { return }
        do { try await monitor.perform(.calibrate) } catch { flow.sendFailed() }
    }

    /// Gọi mỗi khi có khung trạng thái mới (mỗi giây).
    func tick() async {
        flow.update(status: monitor.status, now: now())
        guard flow.wantsLog, !readingLog else { return }
        readingLog = true
        defer { readingLog = false }
        if let log = try? await monitor.readLog() { flow.receive(log: log) }
    }

    func elapsed() -> Double { flow.elapsed(at: now()) }

    func retry() {
        message = nil
        flow.retry()
    }
}
