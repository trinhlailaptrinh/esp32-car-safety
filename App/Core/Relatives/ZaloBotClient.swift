import Foundation

/// Zalo Bot Platform: `https://bot-api.zaloplatforms.com/bot<TOKEN>/<method>` (docs/BAO_NGUOI_THAN_BOT.md mục 2).
/// Không có sendLocation: vị trí đi trong chữ dưới dạng link bản đồ.
nonisolated struct ZaloBotClient: RelativeNotifier {
    let token: String
    let transport: any BotTransport

    var platform: RelativeMessage.Platform { .zalo }

    // MARK: Hàm thuần

    static func request(token: String, method: String, params: [String: Any] = [:]) -> BotRequest {
        let url = URL(string: "https://bot-api.zaloplatforms.com/bot\(token)/\(method)")
            ?? URL(string: "https://bot-api.zaloplatforms.com/")!
        return BotRequest(url: url, body: BotHTTP.json(params))
    }

    static func getMeRequest(token: String) -> BotRequest { request(token: token, method: "getMe") }

    static func sendMessageRequest(token: String, chatID: String, text: String) -> BotRequest {
        request(token: token, method: "sendMessage", params: ["chat_id": chatID, "text": text])
    }

    static func getUpdatesRequest(token: String) -> BotRequest {
        request(token: token, method: "getUpdates", params: ["timeout": 5])
    }

    static func parseGetMe(_ response: BotResponse) throws -> BotIdentity {
        guard let result = try BotHTTP.unwrap(response, context: .token) as? [String: Any],
              let id = BotHTTP.string(result["id"])
        else { throw BotError.badResponse }
        return BotIdentity(id: id, name: (result["account_name"] as? String) ?? "Bot", username: nil)
    }

    static func parseSend(_ response: BotResponse) throws {
        _ = try BotHTTP.unwrap(response, context: .send)
    }

    /// `result` là một sự kiện, không phải mảng. HTTP 408 là hết giờ không có tin: trả rỗng.
    /// Chỉ nhận tin chữ trong chat riêng (`PRIVATE`).
    static func parseUpdates(_ response: BotResponse) throws -> [BotUpdate] {
        if response.status == 408 { return [] }
        guard let event = try BotHTTP.unwrap(response, context: .read) as? [String: Any] else { return [] }
        guard let message = event["message"] as? [String: Any],
              let chat = message["chat"] as? [String: Any],
              (chat["chat_type"] as? String)?.uppercased() == "PRIVATE",
              let chatID = BotHTTP.string(chat["id"]),
              let text = message["text"] as? String
        else { return [] }
        let from = message["from"] as? [String: Any]
        let name = (from?["display_name"] as? String) ?? (from?["first_name"] as? String) ?? "Người thân"
        return [BotUpdate(updateID: nil, chatID: chatID, name: name, text: text)]
    }

    // MARK: RelativeNotifier

    func checkToken() async throws -> BotIdentity {
        try Self.parseGetMe(await BotHTTP.perform(Self.getMeRequest(token: token), via: transport))
    }

    func send(text: String, location: RelativeMessage.Coordinate?, chatID: String) async throws {
        try Self.parseSend(await BotHTTP.perform(
            Self.sendMessageRequest(token: token, chatID: chatID, text: text), via: transport))
    }

    func fetchUpdates(after offset: Int?) async throws -> [BotUpdate] {
        try Self.parseUpdates(await BotHTTP.perform(Self.getUpdatesRequest(token: token), via: transport))
    }
}
