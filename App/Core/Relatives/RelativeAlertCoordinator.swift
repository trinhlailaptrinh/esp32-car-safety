import Foundation
import Observation

/// Một người thân đã nối bot ở một nền tảng.
nonisolated struct RelativeRecipient: Equatable, Sendable {
    var platform: RelativeMessage.Platform
    var chatID: String

    /// Mọi người thân đã nối bot: mỗi người có thể nối cả Telegram lẫn Zalo.
    static func linked(contactIDs: [UUID], credentials: BotCredentialsStore) -> [RelativeRecipient] {
        contactIDs.flatMap { id in
            [RelativeMessage.Platform.telegram, .zalo].compactMap { platform in
                credentials.chatID(platform, relative: id).map { RelativeRecipient(platform: platform, chatID: $0) }
            }
        }
    }
}

/// Lý do không gửi được, đủ ngắn để ghi vào Lịch sử dưới dạng một số.
nonisolated enum RelativeFailure: Int, Equatable, Sendable {
    case noRecipients = 0, network, invalidToken, blocked, rateLimited, other

    init(_ error: BotError) {
        switch error {
        case .network: self = .network
        case .invalidToken: self = .invalidToken
        case .blocked: self = .blocked
        case .rateLimited: self = .rateLimited
        case .webhookActive, .server, .badResponse: self = .other
        }
    }

    /// Token sai hay bị chặn thì thử lại cũng vô ích.
    var isRetryable: Bool { self != .invalidToken && self != .blocked && self != .noRecipients }

    var text: String {
        switch self {
        case .noRecipients: "chưa có người thân nào nối bot"
        case .network: "mất mạng"
        case .invalidToken: "token bot sai hoặc đã bị thu hồi"
        case .blocked: "người thân đã chặn bot hoặc chưa nhắn với bot"
        case .rateLimited: "gửi quá nhanh hoặc hết hạn mức"
        case .other: "máy chủ bot đang lỗi"
        }
    }
}

nonisolated enum RelativeAlertOutcome: Equatable, Sendable {
    case sent(telegram: Int, zalo: Int)
    case simulated
    case failed(RelativeFailure)
}

/// Bọc `beginBackgroundTask` để test không đụng hệ thống.
@MainActor
protocol BackgroundTasking: AnyObject {
    /// `expiration` chạy khi hệ thống sắp thu hồi thời gian nền.
    func begin(expiration: @escaping @MainActor () -> Void) -> Int?
    func end(_ id: Int)
}

/// Báo người thân khi báo động nguy cấp kéo dài (SPEC mục 20): đếm ngược 60 giây, gửi một lần mỗi mức,
/// thử lại khi lỗi, ghi kết quả. Không gọi mạng, vị trí hay đồng hồ trực tiếp: mọi thứ đi qua tham số.
@MainActor
@Observable
final class RelativeAlertCoordinator {
    static let delay: TimeInterval = 60
    /// Chờ trước mỗi lần thử lại: 20 + 40 + 60 giây = 2 phút.
    static let retryDelays: [Duration] = [.seconds(20), .seconds(40), .seconds(60)]
    static let userNameKey = "relativeAlertUserName"
    static let userPhoneKey = "relativeAlertUserPhone"

    /// Thời điểm bắt đầu đếm ngược; `nil` là không có gì chờ gửi.
    private(set) var countdownStart: Date?
    private(set) var isSending = false
    /// Dòng kết quả cho màn báo động; Lịch sử nhận cùng kết quả qua `record`.
    private(set) var lastResult: String?

    @ObservationIgnored private var pendingLevel: AlarmType = .none
    /// Mức đã gửi, đã huỷ hoặc đã xác nhận: chỉ mức cao hơn mới đếm ngược lại.
    @ObservationIgnored private var handled: AlarmType = .none
    @ObservationIgnored private var lastPpm = 0
    @ObservationIgnored private var simulated = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var deliveries: [Task<Void, Never>] = []

    /// Thời gian đếm ngược của bản này: 60 giây, chỉ ngắn lại khi chạy mô phỏng với `-mockTimeScale`.
    let countdownDelay: TimeInterval
    @ObservationIgnored private let isEnabled: () -> Bool
    @ObservationIgnored private let recipients: () -> [RelativeRecipient]
    @ObservationIgnored private let notifier: (RelativeMessage.Platform) -> (any RelativeNotifier)?
    @ObservationIgnored private let simulatedNotifier: (RelativeMessage.Platform) -> any RelativeNotifier
    @ObservationIgnored private let resolveLocation: () async -> ResolvedLocation
    @ObservationIgnored private let userName: () -> String
    @ObservationIgnored private let userPhone: () -> String?
    @ObservationIgnored private let notifications: any NotificationScheduling
    @ObservationIgnored private let background: any BackgroundTasking
    @ObservationIgnored private let record: (RelativeAlertOutcome, Date, Bool) -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async -> Void

    init(isEnabled: @escaping () -> Bool,
         recipients: @escaping () -> [RelativeRecipient],
         notifier: @escaping (RelativeMessage.Platform) -> (any RelativeNotifier)?,
         simulatedNotifier: @escaping (RelativeMessage.Platform) -> any RelativeNotifier = {
             MockRelativeNotifier(platform: $0)
         },
         resolveLocation: @escaping () async -> ResolvedLocation,
         userName: @escaping () -> String,
         userPhone: @escaping () -> String?,
         notifications: any NotificationScheduling,
         background: any BackgroundTasking,
         record: @escaping (RelativeAlertOutcome, Date, Bool) -> Void,
         now: @escaping () -> Date = { .now },
         sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
         countdownDelay: TimeInterval = 60) {
        self.countdownDelay = countdownDelay
        self.isEnabled = isEnabled
        self.recipients = recipients
        self.notifier = notifier
        self.simulatedNotifier = simulatedNotifier
        self.resolveLocation = resolveLocation
        self.userName = userName
        self.userPhone = userPhone
        self.notifications = notifications
        self.background = background
        self.record = record
        self.now = now
        self.sleep = sleep
    }

    // MARK: - Đếm ngược

    /// Số giây còn lại trước khi gửi; `nil` khi không đếm.
    func secondsRemaining(at time: Date) -> Int? {
        guard let start = countdownStart else { return nil }
        return max(0, Int((countdownDelay - time.timeIntervalSince(start)).rounded(.up)))
    }

    /// "Sẽ báo người thân sau 0:45" cho màn báo động.
    func countdownText(at time: Date) -> String? {
        guard let seconds = secondsRemaining(at: time) else { return nil }
        return String(format: "Sẽ báo người thân sau %d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Đầu vào

    /// Gọi với mỗi khung trạng thái.
    func update(_ status: DeviceStatus, simulated: Bool) {
        guard isEnabled() else { return clearAll() }
        self.simulated = simulated
        lastPpm = Int(status.coPpm)
        let level = status.alarm
        if level == .none {
            handled = .none
            countdownStart = nil
            lastResult = nil
        } else if status.silenced {
            markHandled()
        } else if level == .gasWarn {
            countdownStart = nil  // Khí cảnh báo không gửi
        } else if level > handled {
            if countdownStart == nil { countdownStart = now() }
            pendingLevel = level
        } else {
            countdownStart = nil
        }
        tick()
    }

    /// Đã bấm "Đã kiểm tra xe" hoặc "Tắt tiếng 5 phút".
    func acknowledge() { markHandled() }

    /// Nút "Huỷ báo người thân".
    func cancel() { markHandled() }

    /// Gọi lại bất cứ lúc nào (khung mới, đồng hồ giao diện) để đếm ngược chạy tới hết.
    func tick() {
        guard let start = countdownStart, now().timeIntervalSince(start) >= countdownDelay else { return }
        fire(level: pendingLevel)
    }

    /// Nhịp 1 giây để đếm ngược chạy tới hết kể cả khi mạch không gửi khung mới.
    func startTicking() {
        guard ticker == nil else { return }
        let wait = sleep
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                await wait(.seconds(1))
                self?.tick()
            }
        }
    }

    func stopTicking() {
        ticker?.cancel()
        ticker = nil
    }

    /// Đổi nguồn dữ liệu: bỏ mọi thứ đang chờ. Gửi đang chạy dở thì cứ chạy nốt.
    func reset() { clearAll() }

    /// Chờ các lần gửi đang chạy xong (cho test).
    func waitForDeliveries() async {
        for task in deliveries { await task.value }
    }

    // MARK: - Chi tiết

    private func markHandled() {
        if countdownStart != nil { handled = max(handled, pendingLevel) }
        countdownStart = nil
    }

    private func clearAll() {
        countdownStart = nil
        handled = .none
        pendingLevel = .none
        lastResult = nil
    }

    private func fire(level: AlarmType) {
        handled = max(handled, level)
        countdownStart = nil
        let time = now()
        let ppm = (level == .gasDanger || level == .critical) && lastPpm > 0 ? lastPpm : nil
        let simulated = simulated
        isSending = true
        // Hết giờ nền thì huỷ: lần gửi dang dở ghi thất bại thay vì bị treo
        let box = TaskBox()
        let backgroundID = background.begin { box.task?.cancel() }
        let task = Task { [weak self] in
            await self?.deliver(level: level, ppm: ppm, simulated: simulated, at: time)
            self?.finishSending(backgroundID)
        }
        box.task = task
        deliveries.append(task)
    }

    private func finishSending(_ backgroundID: Int?) {
        if let backgroundID { background.end(backgroundID) }
        isSending = false
    }

    private func deliver(level: AlarmType, ppm: Int?, simulated: Bool, at time: Date) async {
        let outcome = await send(level: level, ppm: ppm, simulated: simulated, at: time)
        lastResult = Self.text(outcome, at: time)
        record(outcome, time, simulated)
        if case .failed = outcome { notifications.schedule(.relativeAlertFailed) }
    }

    private func send(level: AlarmType, ppm: Int?, simulated: Bool, at time: Date) async -> RelativeAlertOutcome {
        let place: RelativeMessage.Place = simulated ? .unknown : Self.place(await resolveLocation())
        let name = userName()
        let phone = userPhone()
        func text(_ platform: RelativeMessage.Platform) -> String {
            RelativeMessage.alert(platform: platform, userName: name, alarm: level, at: time, ppm: ppm,
                                  place: place, phone: phone)
        }
        let coordinate: RelativeMessage.Coordinate? = switch place {
        case .current(let c), .parked(let c, _): c
        case .unknown: nil
        }

        if simulated {
            // Bộ gửi giả: không gọi API thật
            for platform in [RelativeMessage.Platform.telegram, .zalo] {
                try? await simulatedNotifier(platform).send(text: text(platform), location: coordinate, chatID: "mo-phong")
            }
            return .simulated
        }

        var pending = recipients()
        guard !pending.isEmpty else { return .failed(.noRecipients) }
        var telegram = 0, zalo = 0
        var failure = RelativeFailure.network
        for attempt in 0...Self.retryDelays.count {
            if attempt > 0 {
                await sleep(Self.retryDelays[attempt - 1])
                if Task.isCancelled { break }
            }
            var retry: [RelativeRecipient] = []
            for recipient in pending {
                guard let notifier = notifier(recipient.platform) else { failure = .invalidToken; continue }
                do {
                    try await notifier.send(text: text(recipient.platform), location: coordinate, chatID: recipient.chatID)
                    if recipient.platform == .telegram { telegram += 1 } else { zalo += 1 }
                } catch {
                    failure = (error as? BotError).map(RelativeFailure.init) ?? .network
                    if failure.isRetryable { retry.append(recipient) }
                }
            }
            pending = retry
            if pending.isEmpty { break }
        }
        // Còn người chưa nhận được thì vẫn nhắc người dùng tự gọi, kể cả khi đã gửi được cho người khác
        if !pending.isEmpty && telegram + zalo > 0 { notifications.schedule(.relativeAlertFailed) }
        return telegram + zalo > 0 ? .sent(telegram: telegram, zalo: zalo) : .failed(failure)
    }

    private static func place(_ resolved: ResolvedLocation) -> RelativeMessage.Place {
        func coordinate(_ p: GeoPoint) -> RelativeMessage.Coordinate {
            RelativeMessage.Coordinate(latitude: p.latitude, longitude: p.longitude)
        }
        return switch resolved {
        case .current(let p): .current(coordinate(p))
        case .parked(let parked): .parked(coordinate(parked.point), recordedAt: parked.recordedAt)
        case .unknown: .unknown
        }
    }

    /// Dòng kết quả cho người dùng, dùng chung cho màn báo động và Lịch sử.
    static func text(_ outcome: RelativeAlertOutcome, at time: Date, timeZone: TimeZone = .current) -> String {
        switch outcome {
        case .sent(let telegram, let zalo):
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let c = calendar.dateComponents([.hour, .minute], from: time)
            let clock = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            return "Đã báo người thân lúc \(clock) (Telegram: \(telegram), Zalo: \(zalo))"
        case .simulated: return "Đã báo (mô phỏng)"
        case .failed(let reason): return "Không gửi được: \(reason.text)"
        }
    }
}

/// Giữ tác vụ gửi để trình xử lý hết giờ nền huỷ được.
private final class TaskBox: @unchecked Sendable {
    var task: Task<Void, Never>?
}
