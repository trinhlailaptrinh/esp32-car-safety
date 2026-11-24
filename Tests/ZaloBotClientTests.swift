import XCTest
@testable import App

final class ZaloBotClientTests: XCTestCase {
    private func client(_ t: FakeBotTransport) -> ZaloBotClient { ZaloBotClient(token: "123:abc-xyz", transport: t) }

    func testGetMeReturnsBotNameFromDocumentedAddress() async throws {
        let t = FakeBotTransport([FakeBotTransport.ok(
            #"{"ok":true,"result":{"id":"b1","account_name":"Bot Xe Nha","account_type":"BASIC","can_join_groups":false}}"#)])
        let bot = try await client(t).checkToken()
        XCTAssertEqual(bot.name, "Bot Xe Nha")
        XCTAssertEqual(t.requests[0].url.absoluteString, "https://bot-api.zaloplatforms.com/bot123:abc-xyz/getMe")
    }

    func testWrongTokenIsInvalidToken() async {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":false,"error_code":401,"description":"Unauthorized"}"#, status: 401)])
        do {
            _ = try await client(t).checkToken()
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .invalidToken) }
    }

    func testSendMessageGoesToDocumentedAddressAndSkipsLocation() async throws {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":true,"result":{"message_id":"m"}}"#)])
        try await client(t).send(text: "Báo động https://maps.apple.com/?ll=1,2",
                                 location: .init(latitude: 1, longitude: 2), chatID: "u42")
        XCTAssertEqual(t.requests.count, 1, "Zalo không có sendLocation")
        XCTAssertEqual(t.requests[0].url.absoluteString, "https://bot-api.zaloplatforms.com/bot123:abc-xyz/sendMessage")
        XCTAssertEqual(bodyJSON(t.requests[0])["chat_id"] as? String, "u42")
    }

    func testBlockedIs422() async {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":false,"error_code":422,"description":"not allowed"}"#, status: 422)])
        do {
            try await client(t).send(text: "x", location: nil, chatID: "u")
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .blocked) }
    }

    func testQuotaIs429() async {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":false,"error_code":429}"#, status: 429)])
        do {
            try await client(t).send(text: "x", location: nil, chatID: "u")
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .rateLimited) }
    }

    func testNoInternetIsNetworkError() async {
        let t = FakeBotTransport([.failure(URLError(.timedOut))])
        do {
            try await client(t).send(text: "x", location: nil, chatID: "u")
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .network) }
    }

    func testGetUpdatesReadsSingleEventPrivateChat() async throws {
        let json = """
        {"ok":true,"result":{"event_name":"message.text.received","message":{"from":{"id":"u9","display_name":"Dì Ba"},"chat":{"id":"u9","chat_type":"PRIVATE"},"text":" abc234 "}}}
        """
        let t = FakeBotTransport([FakeBotTransport.ok(json)])
        let updates = try await client(t).fetchUpdates(after: nil)
        XCTAssertEqual(updates, [BotUpdate(updateID: nil, chatID: "u9", name: "Dì Ba", text: " abc234 ")])
    }

    func testGetUpdatesTimeout408IsEmptyNotError() async throws {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":false,"error_code":408}"#, status: 408)])
        let updates = try await client(t).fetchUpdates(after: nil)
        XCTAssertTrue(updates.isEmpty)
    }

    func testGetUpdatesIgnoresGroupChat() async throws {
        let json = #"{"ok":true,"result":{"event_name":"message.text.received","message":{"from":{"id":"a"},"chat":{"id":"g","chat_type":"GROUP"},"text":"ABC234"}}}"#
        let t = FakeBotTransport([FakeBotTransport.ok(json)])
        let updates = try await client(t).fetchUpdates(after: nil)
        XCTAssertTrue(updates.isEmpty)
    }
}
