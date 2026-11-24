import XCTest
@testable import App

final class TelegramBotClientTests: XCTestCase {
    private let place = RelativeMessage.Coordinate(latitude: 10.5, longitude: 106.25)

    private func client(_ t: FakeBotTransport) -> TelegramBotClient { TelegramBotClient(token: "123:abc", transport: t) }

    func testGetMeWithValidTokenReturnsBotName() async throws {
        let t = FakeBotTransport([FakeBotTransport.ok(
            #"{"ok":true,"result":{"id":123,"is_bot":true,"first_name":"Xe Nha Minh","username":"xe_nha_bot"}}"#)])
        let bot = try await client(t).checkToken()
        XCTAssertEqual(bot.name, "Xe Nha Minh")
        XCTAssertEqual(bot.username, "xe_nha_bot")
        XCTAssertEqual(t.requests[0].url.absoluteString, "https://api.telegram.org/bot123:abc/getMe")
    }

    func testGetMeWithWrongTokenIsInvalidToken() async {
        let t = FakeBotTransport([FakeBotTransport.ok(
            #"{"ok":false,"error_code":401,"description":"Unauthorized"}"#, status: 401)])
        do {
            _ = try await client(t).checkToken()
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .invalidToken) }
    }

    func testNoInternetIsNetworkError() async {
        let t = FakeBotTransport([.failure(URLError(.notConnectedToInternet))])
        do {
            _ = try await client(t).checkToken()
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .network) }
    }

    func testSendCallsSendMessageThenSendLocation() async throws {
        let ok = FakeBotTransport.ok(#"{"ok":true,"result":{"message_id":7}}"#)
        let t = FakeBotTransport([ok, ok])
        try await client(t).send(text: "Báo động", location: place, chatID: "-100777")
        XCTAssertEqual(t.requests.map { $0.url.lastPathComponent }, ["sendMessage", "sendLocation"])
        let msg = bodyJSON(t.requests[0])
        XCTAssertEqual(msg["chat_id"] as? String, "-100777")
        XCTAssertEqual(msg["text"] as? String, "Báo động")
        let loc = bodyJSON(t.requests[1])
        XCTAssertEqual(loc["latitude"] as? Double, 10.5)
        XCTAssertEqual(loc["longitude"] as? Double, 106.25)
    }

    func testSendWithoutLocationOnlySendsMessage() async throws {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":true,"result":{}}"#)])
        try await client(t).send(text: "x", location: nil, chatID: "5")
        XCTAssertEqual(t.requests.count, 1)
    }

    func testBlockedBotIsClassified() async {
        let t = FakeBotTransport([FakeBotTransport.ok(
            #"{"ok":false,"error_code":403,"description":"Forbidden: bot was blocked by the user"}"#, status: 403)])
        do {
            try await client(t).send(text: "x", location: place, chatID: "5")
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .blocked) }
        XCTAssertEqual(t.requests.count, 1, "lỗi chặn thì không gửi tiếp vị trí")
    }

    func testRateLimitIsClassified() async {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":false,"error_code":429}"#, status: 429)])
        do {
            try await client(t).send(text: "x", location: nil, chatID: "5")
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .rateLimited) }
    }

    func testGetUpdatesExtractsChatIDAndNameAndAcknowledgesOffset() async throws {
        let json = """
        {"ok":true,"result":[
         {"update_id":41,"message":{"chat":{"id":99887,"type":"private"},"from":{"first_name":"Mẹ"},"text":"/start ABC234"}},
         {"update_id":42,"message":{"chat":{"id":-100123,"type":"group","title":"Gia đình"},"from":{"first_name":"Bố"},"text":"xin chào"}},
         {"update_id":43,"my_chat_member":{}}]}
        """
        let t = FakeBotTransport([FakeBotTransport.ok(json)])
        let updates = try await client(t).fetchUpdates(after: 40)
        XCTAssertEqual(updates, [
            BotUpdate(updateID: 41, chatID: "99887", name: "Mẹ", text: "/start ABC234"),
            BotUpdate(updateID: 42, chatID: "-100123", name: "Bố", text: "xin chào"),
        ])
        XCTAssertEqual(bodyJSON(t.requests[0])["offset"] as? Int, 41)
    }

    func testGetUpdatesWithConflictAsksToRemoveWebhook() async {
        let t = FakeBotTransport([FakeBotTransport.ok(#"{"ok":false,"error_code":409}"#, status: 409)])
        do {
            _ = try await client(t).fetchUpdates(after: nil)
            XCTFail("phải lỗi")
        } catch { XCTAssertEqual(error as? BotError, .webhookActive) }
    }
}
