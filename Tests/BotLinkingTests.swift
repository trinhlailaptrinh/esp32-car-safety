import XCTest
@testable import App

final class BotLinkingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ p: RelativeMessage.Platform) -> BotLinkingSession {
        BotLinkingSession(platform: p, code: "K7M2QX", issuedAt: t0)
    }

    private func update(_ text: String, chat: String = "555", name: String = "Mẹ") -> BotUpdate {
        BotUpdate(updateID: nil, chatID: chat, name: name, text: text)
    }

    // MARK: Mã và link

    func testGeneratedCodeIsShortAndUnambiguous() {
        for _ in 0..<50 {
            let s = BotLinkingSession.start(platform: .zalo, now: t0)
            XCTAssertEqual(s.code.count, 6)
            XCTAssertTrue(s.code.allSatisfy { BotLinkingSession.alphabet.contains($0) })
            XCTAssertFalse(s.code.contains(where: { "01OI".contains($0) }))
        }
    }

    func testTelegramLinkCarriesStartCode() {
        XCTAssertEqual(session(.telegram).telegramLink(botUsername: "@xe_nha_bot")?.absoluteString,
                       "https://t.me/xe_nha_bot?start=K7M2QX")
    }

    func testZaloLinkHasNoStartParameter() throws {
        let url = try XCTUnwrap(BotLinkingSession.zaloLink(botID: "b1"))
        XCTAssertNil(URLComponents(url: url, resolvingAgainstBaseURL: false)?.query)
        XCTAssertFalse(url.absoluteString.contains("start"))
        XCTAssertFalse(url.absoluteString.contains("K7M2QX"))
    }

    // MARK: Nhận mã

    func testTelegramStartWithCodeLinks() {
        var s = session(.telegram)
        XCTAssertEqual(s.consume([update("/start K7M2QX")], now: t0 + 60),
                       LinkedRelative(chatID: "555", name: "Mẹ"))
    }

    func testZaloTypedCodeWithExtraSpacesAndOtherCaseLinks() {
        var s = session(.zalo)
        XCTAssertEqual(s.consume([update("  k7m2qx \n")], now: t0 + 5)?.chatID, "555")
    }

    func testZaloMessageWithMoreThanCodeIsIgnored() {
        var s = session(.zalo)
        XCTAssertNil(s.consume([update("mã là K7M2QX nhé")], now: t0))
        XCTAssertNil(s.consume([update("/start K7M2QX")], now: t0))
    }

    func testWrongCodeIsIgnoredAndSessionStaysOpen() {
        var s = session(.telegram)
        XCTAssertNil(s.consume([update("/start ZZZZZZ"), update("xin chào")], now: t0))
        XCTAssertNotNil(s.consume([update("/start K7M2QX")], now: t0 + 1))
    }

    func testCodeWorksOnlyOnce() {
        var s = session(.zalo)
        XCTAssertNotNil(s.consume([update("K7M2QX")], now: t0))
        XCTAssertNil(s.consume([update("K7M2QX", chat: "999", name: "Người lạ")], now: t0 + 1))
    }

    func testCodeExpiresAfterTenMinutes() {
        var late = session(.telegram)
        XCTAssertNil(late.consume([update("/start K7M2QX")], now: t0 + 601))
        var edge = session(.telegram)
        XCTAssertNotNil(edge.consume([update("/start K7M2QX")], now: t0 + 600))
    }

    // MARK: Poller và câu trả lời

    func testPollLinksAndRepliesWithConsentText() async throws {
        let bot = MockRelativeNotifier(platform: .telegram)
        bot.pending = [BotUpdate(updateID: 8, chatID: "555", name: "Mẹ", text: "/start K7M2QX")]
        var poller = BotLinkPoller(notifier: bot, session: session(.telegram), userName: "Minh")
        let out = try await poller.poll(now: t0 + 30)
        XCTAssertEqual(out?.relative, LinkedRelative(chatID: "555", name: "Mẹ"))
        XCTAssertEqual(out?.replied, true)
        XCTAssertEqual(bot.sent.count, 1)
        let reply = bot.sent[0].text
        XCTAssertEqual(bot.sent[0].chatID, "555")
        XCTAssertTrue(reply.contains("Minh"))
        XCTAssertTrue(reply.contains("cảnh báo"))
        XCTAssertTrue(reply.contains("vị trí"))
        XCTAssertTrue(reply.contains("chặn bot"))
        XCTAssertTrue(reply.contains("dừng"))
    }

    func testPollIgnoresExpiredCodeAndDoesNotReply() async throws {
        let bot = MockRelativeNotifier(platform: .zalo)
        bot.pending = [update("K7M2QX")]
        var poller = BotLinkPoller(notifier: bot, session: session(.zalo), userName: "Minh")
        let out = try await poller.poll(now: t0 + 700)
        XCTAssertNil(out)
        XCTAssertTrue(bot.sent.isEmpty)
    }

    func testLinkSucceedsEvenIfReplyFails() async throws {
        let bot = MockRelativeNotifier(platform: .zalo)
        bot.pending = [update("K7M2QX")]
        bot.sendError = .network
        var poller = BotLinkPoller(notifier: bot, session: session(.zalo), userName: "Minh")
        let out = try await poller.poll(now: t0)
        XCTAssertEqual(out?.relative.chatID, "555")
        XCTAssertEqual(out?.replied, false)
    }

    func testReplyWithEmptyAndVeryLongNamesStaysReadable() {
        let long = String(repeating: "A", count: 500)
        let reply = BotLinkingSession.welcomeReply(userName: long, relativeName: "")
        XCTAssertLessThan(reply.count, 400)
        XCTAssertTrue(reply.contains("dừng"))
    }

    // MARK: Keychain

    func testTokenAndChatIDAreKeptInSecretStoreNotUserDefaults() {
        let before = UserDefaults.standard.dictionaryRepresentation().count
        let store = MemorySecretStore()
        let creds = BotCredentialsStore(store: store)
        let rel = UUID()
        XCTAssertTrue(creds.saveToken(" 123:secret-token \n", for: .telegram))
        XCTAssertTrue(creds.saveChatID("555", for: .telegram, relative: rel))
        XCTAssertEqual(creds.token(.telegram), "123:secret-token")
        XCTAssertEqual(creds.chatID(.telegram, relative: rel), "555")
        let defaults = UserDefaults.standard.dictionaryRepresentation()
        XCTAssertEqual(defaults.count, before)
        XCTAssertFalse("\(defaults)".contains("secret-token"))
    }

    func testRemoveBotClearsTokenAndChatIDsOfThatPlatformOnly() {
        let creds = BotCredentialsStore(store: MemorySecretStore())
        let a = UUID(), b = UUID()
        creds.saveToken("t1", for: .telegram)
        creds.saveToken("z1", for: .zalo)
        creds.saveChatID("1", for: .telegram, relative: a)
        creds.saveChatID("2", for: .telegram, relative: b)
        creds.saveChatID("3", for: .zalo, relative: a)
        creds.removeBot(.telegram)
        XCTAssertNil(creds.token(.telegram))
        XCTAssertNil(creds.chatID(.telegram, relative: a))
        XCTAssertNil(creds.chatID(.telegram, relative: b))
        XCTAssertEqual(creds.token(.zalo), "z1")
        XCTAssertEqual(creds.chatID(.zalo, relative: a), "3")
    }

    func testEmptyTokenIsNotSaved() {
        let creds = BotCredentialsStore(store: MemorySecretStore())
        XCTAssertFalse(creds.saveToken("   ", for: .zalo))
        XCTAssertNil(creds.token(.zalo))
    }

    func testRealKeychainRoundTripAndRemove() {
        let store = KeychainSecretStore(service: "vn.xeantoan.bot.test.\(UUID().uuidString)")
        let creds = BotCredentialsStore(store: store)
        let rel = UUID()
        guard creds.saveToken("abc:def", for: .telegram) else {
            return XCTFail("Keychain không ghi được")
        }
        creds.saveChatID("77", for: .telegram, relative: rel)
        XCTAssertEqual(creds.token(.telegram), "abc:def")
        XCTAssertEqual(creds.chatID(.telegram, relative: rel), "77")
        creds.removeBot(.telegram)
        XCTAssertNil(creds.token(.telegram))
        XCTAssertNil(creds.chatID(.telegram, relative: rel))
        XCTAssertTrue(store.allKeys().isEmpty)
    }
}
