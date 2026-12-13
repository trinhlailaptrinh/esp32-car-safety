import Foundation
import Observation

/// Cài đặt Báo người thân: đồng ý, bật/tắt, và người thân nào đã nhận được tin thử (mục 16, 20).
/// Token và chat_id không nằm ở đây: chỉ ở Keychain qua `BotCredentialsStore`.
@MainActor @Observable
final class RelativeAlertSettings {
    static let consentKey = "relativeAlertConsent"
    static let confirmationsKey = "relativeAlertTestConfirmations"
    /// Quá ngần này ngày kể từ lần gửi thử thành công gần nhất thì nhắc gửi lại.
    static let reminderDays = 30

    enum TestResult: Equatable {
        case sent
        case failed(String)

        /// Câu báo kết quả hiện dưới nút Gửi tin thử.
        func text(platformName: String) -> String {
            switch self {
            case .sent: "Đã gửi tin thử qua \(platformName)."
            case let .failed(message): message
            }
        }
    }

    /// Kênh người dùng vừa bấm Gỡ bot, đang chờ hỏi xác nhận. Chưa xác nhận thì chưa xoá gì.
    private(set) var pendingRemoval: RelativeMessage.Platform?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let credentials: BotCredentialsStore
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let makeNotifier: (RelativeMessage.Platform, String) -> any RelativeNotifier
    @ObservationIgnored private let requestLocation: @MainActor () -> Void

    private(set) var hasConsented: Bool
    private(set) var isEnabled: Bool
    private var confirmations: [String: Double]
    private(set) var isTesting = false
    private var nameRevision = 0

    init(defaults: UserDefaults, credentials: BotCredentialsStore = BotCredentialsStore(),
         makeNotifier: @escaping (RelativeMessage.Platform, String) -> any RelativeNotifier = {
             RelativeAlertSettings.liveNotifier($0, token: $1) },
         now: @escaping @MainActor () -> Date = { Date() },
         requestLocation: @escaping @MainActor () -> Void = {}) {
        self.defaults = defaults
        self.requestLocation = requestLocation
        self.credentials = credentials
        self.makeNotifier = makeNotifier
        self.now = now
        hasConsented = defaults.bool(forKey: Self.consentKey)
        isEnabled = defaults.bool(forKey: ParkingLocator.enabledKey)
        confirmations = (defaults.dictionary(forKey: Self.confirmationsKey) as? [String: Double]) ?? [:]
        // Người đã bật từ trước mà chưa từng được hỏi quyền vị trí
        if isEnabled { requestLocation() }
    }

    // MARK: - Đồng ý và bật

    func consent() {
        hasConsented = true
        defaults.set(true, forKey: Self.consentKey)
    }

    /// Chưa đồng ý thì không bật được. Tắt thì luôn được.
    @discardableResult
    func setEnabled(_ on: Bool) -> Bool {
        if on && !hasConsented { return false }
        isEnabled = on
        defaults.set(on, forKey: ParkingLocator.enabledKey)
        if on { requestLocation() }
        return true
    }

    // MARK: - Xác nhận bằng tin thử

    private func key(_ platform: RelativeMessage.Platform, _ relative: UUID) -> String {
        "\(platform).\(relative.uuidString)"
    }

    func isLinked(_ platform: RelativeMessage.Platform, relative: UUID) -> Bool {
        credentials.chatID(platform, relative: relative) != nil
    }

    func linkedPlatforms(relative: UUID) -> [RelativeMessage.Platform] {
        [.telegram, .zalo].filter { isLinked($0, relative: relative) }
    }

    func lastSuccessfulTest(_ platform: RelativeMessage.Platform, relative: UUID) -> Date? {
        confirmations[key(platform, relative)].map { Date(timeIntervalSince1970: $0) }
    }

    /// Đã nối nhưng chưa có tin thử nào gửi thành công.
    func isUnconfirmed(_ platform: RelativeMessage.Platform, relative: UUID) -> Bool {
        isLinked(platform, relative: relative) && lastSuccessfulTest(platform, relative: relative) == nil
    }

    func hasUnconfirmed(relative: UUID) -> Bool {
        linkedPlatforms(relative: relative).contains { isUnconfirmed($0, relative: relative) }
    }

    /// Lần gửi thử thành công gần nhất (trong số người đang nối) đã quá 30 ngày.
    func needsTestReminder(relatives: [UUID]) -> Bool {
        let times = relatives.flatMap { id in
            linkedPlatforms(relative: id).compactMap { lastSuccessfulTest($0, relative: id) }
        }
        guard let latest = times.max() else { return false }
        return now().timeIntervalSince(latest) > Double(Self.reminderDays) * 86_400
    }

    /// Gửi tin thử tới một người thân qua một kênh. Thành công mới ghi nhận "đã xác nhận".
    func sendTest(platform: RelativeMessage.Platform, relative: UUID, userName: String,
                  notifier: (RelativeMessage.Platform) -> (any RelativeNotifier)?) async -> TestResult {
        guard !isTesting else { return .failed("Đang gửi tin thử, hãy chờ một lúc.") }
        guard let chat = credentials.chatID(platform, relative: relative) else {
            return .failed("Người thân này chưa nối với bot.")
        }
        guard let client = notifier(platform) else {
            return .failed("Chưa có token bot. Hãy nối lại bot.")
        }
        isTesting = true
        defer { isTesting = false }
        do {
            try await client.send(text: RelativeMessage.test(platform: platform, userName: userName),
                                  location: nil, chatID: chat)
        } catch let error as BotError {
            return .failed(error.message)
        } catch {
            return .failed(BotError.network.message)
        }
        confirmations[key(platform, relative)] = now().timeIntervalSince1970
        defaults.set(confirmations, forKey: Self.confirmationsKey)
        return .sent
    }

    /// Gỡ bot: xoá token, chat_id và mọi xác nhận của kênh đó.
    func removeBot(_ platform: RelativeMessage.Platform) {
        credentials.removeBot(platform)
        confirmations = confirmations.filter { !$0.key.hasPrefix("\(platform).") }
        defaults.set(confirmations, forKey: Self.confirmationsKey)
    }

    func hasBot(_ platform: RelativeMessage.Platform) -> Bool { credentials.token(platform) != nil }

    /// Bấm Gỡ bot: chỉ mở hộp hỏi xác nhận.
    func requestRemoveBot(_ platform: RelativeMessage.Platform) { pendingRemoval = platform }

    /// Người dùng xác nhận trong hộp thoại: lúc này mới xoá.
    func confirmRemoveBot() {
        guard let platform = pendingRemoval else { return }
        pendingRemoval = nil
        removeBot(platform)
    }

    func cancelRemoveBot() { pendingRemoval = nil }
}

extension RelativeAlertSettings {
    /// Bot thật theo kênh; bản Mô phỏng dùng bot giả để không gọi mạng.
    static func liveNotifier(_ platform: RelativeMessage.Platform, token: String) -> any RelativeNotifier {
        switch platform {
        case .telegram: TelegramBotClient(token: token, transport: URLSessionBotTransport())
        case .zalo: ZaloBotClient(token: token, transport: URLSessionBotTransport())
        }
    }

    /// Tên người dùng hiện trong tin gửi người thân.
    var userName: String { _ = nameRevision; return defaults.string(forKey: RelativeAlertCoordinator.userNameKey) ?? "" }

    func setUserName(_ name: String) {
        defaults.set(String(name.prefix(RelativeMessage.maxNameLength)), forKey: RelativeAlertCoordinator.userNameKey)
        nameRevision += 1
    }

    func notifier(_ platform: RelativeMessage.Platform) -> (any RelativeNotifier)? {
        credentials.token(platform).map { makeNotifier(platform, $0) }
    }

    func linkModel(_ platform: RelativeMessage.Platform, relative: UUID) -> RelativeLinkModel {
        RelativeLinkModel(platform: platform, relative: relative, credentials: credentials,
                          makeNotifier: makeNotifier, userName: { [defaults] in
                              defaults.string(forKey: RelativeAlertCoordinator.userNameKey) ?? "" })
    }
}
