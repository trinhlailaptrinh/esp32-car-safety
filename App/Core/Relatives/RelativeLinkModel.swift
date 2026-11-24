import Foundation
import Observation

/// Nối một người thân với bot của một kênh: dán token (nếu chưa có), hiện link/QR/mã, chờ người thân nhắn mã (mục 21).
@MainActor @Observable
final class RelativeLinkModel {
    enum Phase: Equatable {
        case needsToken
        case checking
        /// Đang chờ người thân; `link` mở bot (Telegram kèm mã), `botName` hiện cho người dùng.
        case waiting(code: String, link: URL?, botName: String)
        case linked(name: String)
        case failed(String)
    }

    let platform: RelativeMessage.Platform
    let relative: UUID
    private(set) var phase: Phase

    @ObservationIgnored private let credentials: BotCredentialsStore
    @ObservationIgnored private let makeNotifier: (RelativeMessage.Platform, String) -> any RelativeNotifier
    @ObservationIgnored private let userName: () -> String
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var poller: BotLinkPoller?
    @ObservationIgnored private var identity: BotIdentity?

    init(platform: RelativeMessage.Platform, relative: UUID, credentials: BotCredentialsStore,
         makeNotifier: @escaping (RelativeMessage.Platform, String) -> any RelativeNotifier,
         userName: @escaping () -> String, now: @escaping () -> Date = { Date() }) {
        self.platform = platform
        self.relative = relative
        self.credentials = credentials
        self.makeNotifier = makeNotifier
        self.userName = userName
        self.now = now
        phase = credentials.token(platform) == nil ? .needsToken : .checking
    }

    var hasToken: Bool { credentials.token(platform) != nil }

    /// Kiểm token đã lưu rồi bắt đầu một lượt nối mới.
    func begin() async {
        guard let token = credentials.token(platform) else { phase = .needsToken; return }
        await start(token: token, save: false)
    }

    /// Người dùng dán token: kiểm thật rồi mới lưu vào Keychain.
    func submit(token: String) async {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { phase = .failed("Hãy dán token của bot."); return }
        await start(token: clean, save: true)
    }

    private func start(token: String, save: Bool) async {
        phase = .checking
        let notifier = makeNotifier(platform, token)
        do {
            let who = try await notifier.checkToken()
            if save && !credentials.saveToken(token, for: platform) {
                phase = .failed("Không lưu được token vào Keychain. Hãy thử lại.")
                return
            }
            identity = who
            let session = BotLinkingSession.start(platform: platform, now: now())
            poller = BotLinkPoller(notifier: notifier, session: session, userName: userName())
            phase = .waiting(code: session.code, link: link(for: session, who), botName: who.name)
        } catch let error as BotError {
            phase = .failed(error.message)
        } catch {
            phase = .failed(BotError.network.message)
        }
    }

    private func link(for session: BotLinkingSession, _ who: BotIdentity) -> URL? {
        switch platform {
        case .telegram: who.username.flatMap { session.telegramLink(botUsername: $0) }
        case .zalo: BotLinkingSession.zaloLink(botID: who.id)
        }
    }

    /// Hỏi bot có ai nhắn mã chưa. Gọi lặp khi đang ở trạng thái chờ.
    func poll() async {
        guard case .waiting = phase, var poller else { return }
        if poller.session.isExpired(now: now()) {
            phase = .failed("Mã nối đã hết hạn sau 10 phút. Hãy tạo mã mới.")
            return
        }
        do {
            let outcome = try await poller.poll(now: now())
            self.poller = poller
            if let outcome {
                credentials.saveChatID(outcome.relative.chatID, for: platform, relative: relative)
                phase = .linked(name: outcome.relative.name)
            }
        } catch let error as BotError {
            self.poller = poller
            phase = .failed(error.message)
        } catch {
            phase = .failed(BotError.network.message)
        }
    }
}
