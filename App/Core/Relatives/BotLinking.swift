import Foundation

nonisolated struct LinkedRelative: Equatable, Sendable {
    var chatID: String
    var name: String
}

/// Một lượt nối người thân bằng mã ngắn, dùng một lần, hết hạn sau 10 phút (SPEC mục 21).
/// Giá trị thuần: giờ truyền qua tham số, không gọi mạng.
nonisolated struct BotLinkingSession: Equatable, Sendable {
    static let lifetime: TimeInterval = 10 * 60
    static let codeLength = 6
    /// Bỏ 0/O, 1/I để người thân gõ không nhầm.
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    let platform: RelativeMessage.Platform
    let code: String
    let issuedAt: Date
    private(set) var used = false

    init(platform: RelativeMessage.Platform, code: String, issuedAt: Date) {
        self.platform = platform
        self.code = code.uppercased()
        self.issuedAt = issuedAt
    }

    static func start(
        platform: RelativeMessage.Platform, now: Date,
        using generator: inout some RandomNumberGenerator
    ) -> BotLinkingSession {
        let code = String((0..<codeLength).map { _ in alphabet.randomElement(using: &generator) ?? "A" })
        return BotLinkingSession(platform: platform, code: code, issuedAt: now)
    }

    static func start(platform: RelativeMessage.Platform, now: Date) -> BotLinkingSession {
        var generator = SystemRandomNumberGenerator()
        return start(platform: platform, now: now, using: &generator)
    }

    func isExpired(now: Date) -> Bool { now.timeIntervalSince(issuedAt) > Self.lifetime }

    /// Telegram: `https://t.me/<bot>?start=<mã>`, người thân chỉ bấm Bắt đầu.
    func telegramLink(botUsername: String) -> URL? {
        let name = botUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@ \n"))
        guard !name.isEmpty else { return nil }
        return URL(string: "https://t.me/\(name)?start=\(code)")
    }

    /// Zalo không có tham số start: link chỉ mở bot, người thân tự gõ mã.
    static func zaloLink(botID: String) -> URL? {
        let id = botID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }
        return URL(string: "https://zalo.me/\(id)")
    }

    /// Tin có phải mã nối không: Telegram nhận `/start <mã>` (hoặc chỉ mã), Zalo chỉ nhận tin gồm đúng mã.
    /// Bỏ khoảng trắng thừa, không phân biệt hoa thường.
    func matches(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map { $0.uppercased() }
        switch platform {
        case .telegram:
            if words == [code] { return true }
            return words.count == 2 && words[1] == code
                && (words[0] == "/START" || words[0].hasPrefix("/START@"))
        case .zalo:
            return words == [code]
        }
    }

    /// Duyệt tin mới; gặp tin khớp mã còn hạn thì lấy `chat_id` và tên, rồi mã hết tác dụng.
    mutating func consume(_ updates: [BotUpdate], now: Date) -> LinkedRelative? {
        guard !used, !isExpired(now: now) else { return nil }
        for update in updates where matches(update.text) {
            used = true
            return LinkedRelative(chatID: update.chatID, name: update.name)
        }
        return nil
    }

    /// Câu bot trả lời người thân sau khi nối xong.
    static func welcomeReply(userName: String, relativeName: String) -> String {
        func clean(_ s: String, _ n: Int) -> String {
            let one = s.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            return String(one.prefix(n))
        }
        let user = clean(userName, RelativeMessage.maxNameLength)
        let owner = user.isEmpty ? "người dùng app" : user
        let relative = clean(relativeName, RelativeMessage.maxNameLength)
        let hello = relative.isEmpty ? "Xin chào!" : "Xin chào \(relative)!"
        return "✅ \(hello) Bạn đã được nối với Xe An Toàn của \(owner). "
            + "Khi xe báo động, bạn sẽ nhận cảnh báo kèm vị trí qua bot này. "
            + "Muốn ngừng nhận, hãy chặn bot hoặc nhắn \"dừng\"."
    }
}

/// Đọc tin mới của bot (không webhook), nối người thân và trả lời họ.
nonisolated struct BotLinkPoller: Sendable {
    struct Outcome: Equatable, Sendable {
        var relative: LinkedRelative
        /// Câu trả lời đã gửi được chưa; nối vẫn thành công nếu chưa.
        var replied: Bool
    }

    let notifier: any RelativeNotifier
    private(set) var session: BotLinkingSession
    private(set) var lastUpdateID: Int?
    let userName: String

    init(notifier: any RelativeNotifier, session: BotLinkingSession, userName: String) {
        self.notifier = notifier
        self.session = session
        self.userName = userName
    }

    /// Gọi lặp khi đang ở màn nối người thân. Lỗi mạng ném ra để màn hình hiện lời thường.
    mutating func poll(now: Date) async throws -> Outcome? {
        let updates = try await notifier.fetchUpdates(after: lastUpdateID)
        if let top = updates.compactMap(\.updateID).max() { lastUpdateID = max(top, lastUpdateID ?? top) }
        guard let relative = session.consume(updates, now: now) else { return nil }
        let reply = BotLinkingSession.welcomeReply(userName: userName, relativeName: relative.name)
        let replied = (try? await notifier.send(text: reply, location: nil, chatID: relative.chatID)) != nil
        return Outcome(relative: relative, replied: replied)
    }
}
