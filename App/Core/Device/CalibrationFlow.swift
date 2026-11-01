import Foundation

/// Các bước hiệu chuẩn có hướng dẫn: ra nơi thoáng, kiểm làm nóng, đo, đọc kết quả từ nhật ký.
/// Thuần: thời gian (giây) truyền vào, không tự gọi đồng hồ hay mạch.
nonisolated struct CalibrationFlow: Equatable, Sendable {
    /// Mạch đo 2 giây; quá ngần này mà chưa có kết quả thì coi như không xong.
    static let timeoutSec = 15.0
    static let measureSec = 2.0

    enum Outcome: Equatable, Sendable {
        case success(r0: Double)
        case failed
        case timedOut
    }

    enum Blocker: Equatable, Sendable {
        case notConnected, gasOff, gasFault
        case warmingUp(secondsLeft: Int)

        var text: String {
            switch self {
            case .notConnected: "Chưa nối thiết bị. Hãy nối rồi quay lại."
            case .gasOff: "Cảm biến khí đang tắt. Bật lại ở màn Thiết bị rồi đo."
            case .gasFault: "Cảm biến khí không đọc được. Kiểm tra dây nối rồi thử lại."
            case .warmingUp(let left) where left > 0: "Cảm biến đang làm nóng, còn \(left) giây."
            case .warmingUp: "Cảm biến chưa sẵn sàng, chờ thêm một chút."
            }
        }
    }

    enum Step: Equatable, Sendable {
        case ventilate, warmupCheck, running, result(Outcome)
    }

    private(set) var step = Step.ventilate
    private(set) var startedAt: Double?
    private var baselineBoot: UInt16?
    private var baselineCount = 0
    private var calibratingNow = true

    /// Lý do chưa cho đo; `nil` là đo được.
    static func blocker(for status: DeviceStatus?, connected: Bool) -> Blocker? {
        guard connected, let s = status else { return .notConnected }
        if !s.gasOn { return .gasOff }
        if s.gasFault { return .gasFault }
        if s.warmupSec > 0 || !s.gasValid { return .warmingUp(secondsLeft: Int(s.warmupSec)) }
        return nil
    }

    mutating func confirmVentilated() {
        if step == .ventilate { step = .warmupCheck }
    }

    /// Chụp nhật ký trước khi gửi lệnh để sau chỉ nhận kết quả mới. Trả `true` khi được gửi lệnh 5.
    mutating func begin(status: DeviceStatus?, connected: Bool, log: EventLog, now: Double) -> Bool {
        guard step == .warmupCheck, Self.blocker(for: status, connected: connected) == nil else { return false }
        baselineBoot = log.bootId
        baselineCount = Self.calibrations(in: log).count
        startedAt = now
        calibratingNow = true
        step = .running
        return true
    }

    /// Lệnh không tới được mạch.
    mutating func sendFailed() {
        if step == .running { step = .result(.failed) }
    }

    mutating func update(status: DeviceStatus?, now: Double) {
        guard step == .running, let startedAt else { return }
        calibratingNow = status?.calibrating ?? true
        if now - startedAt > Self.timeoutSec { step = .result(.timedOut) }
    }

    /// Cờ `calibrating` đã tắt (xong hoặc mạch từ chối ngay): lúc này mới đọc nhật ký.
    var wantsLog: Bool { step == .running && !calibratingNow }

    mutating func receive(log: EventLog) {
        guard step == .running else { return }
        let all = Self.calibrations(in: log)
        let fresh = log.bootId == baselineBoot ? all.dropFirst(baselineCount) : all[...]
        guard let event = fresh.last else { return }
        step = .result(event.arg == 1 ? .success(r0: Double(event.value) / 100) : .failed)
    }

    func elapsed(at now: Double) -> Double {
        startedAt.map { min(max(now - $0, 0), Self.measureSec) } ?? 0
    }

    mutating func retry() {
        self = CalibrationFlow()
    }

    private static func calibrations(in log: EventLog) -> [LogEvent] {
        log.events.filter { $0.kind == .calibrated }
    }
}
