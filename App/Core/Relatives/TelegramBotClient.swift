import Foundation

/// Bot Telegram: `https://api.telegram.org/bot<TOKEN>/<method>` (docs/BAO_NGUOI_THAN_BOT.md mục 1).
nonisolated struct TelegramBotClient: RelativeNotifier {
    let token: String
    let transport: any BotTransport

    var platform: RelativeMessage.Platform { .telegram }

    // MARK: Hàm thuần

    static func request(token: String, method: String, params: [String: Any] = [:]) -> BotRequest {
        let url = URL(string: "https://api.telegram.org/bot\(token)/\(method)")
            ?? URL(string: "https://api.telegram.org/")!
        return BotRequest(url: url, body: BotHTTP.json(params))
    }

    static func getMeRequest(token: String) -> BotRequest { request(token: token, method: "getMe") }

    static func sendMessageRequest(token: String, chatID: String, text: String) -> BotRequest {
        request(token: token, method: "sendMessage", params: ["chat_id": chatID, "text": text])
    }

    static func sendLocationRequest(token: String, chatID: String, location: RelativeMessage.Coordinate) -> BotRequest {
        request(token: token, method: "sendLocation", params: [
            "chat_id": chatID, "latitude": location.latitude, "longitude": location.longitude,
        ])
    }

    static func getUpdatesRequest(token: String, offset: Int?) -> BotRequest {
        var params: [String: Any] = ["timeout": 0, "allowed_updates": ["message"]]
        if let offset { params["offset"] = offset + 1 }
        return request(token: token, method: "getUpdates", params: params)
    }

    static func parseGetMe(_ response: BotResponse) throws -> BotIdentity {
        guard let result = try BotHTTP.unwrap(response, context: .token) as? [String: Any],
              let id = BotHTTP.string(result["id"])
        else { throw BotError.badResponse }
        let username = result["username"] as? String
        let name = (result["first_name"] as? String) ?? username ?? "Bot"
        return BotIdentity(id: id, name: name, username: username)
    }

    static func parseSend(_ response: BotResponse) throws {
        _ = try BotHTTP.unwrap(response, context: .send)
    }

    /// Chỉ giữ tin chữ; tên lấy từ `from.first_name`, nhóm thì lấy tên nhóm.
    static func parseUpdates(_ response: BotResponse) throws -> [BotUpdate] {
        guard let list = try BotHTTP.unwrap(response, context: .read) as? [[String: Any]] else {
            throw BotError.badResponse
        }
        return list.compactMap { item in
            guard let message = item["message"] as? [String: Any],
                  let chat = message["chat"] as? [String: Any],
                  let chatID = BotHTTP.string(chat["id"]),
                  let text = message["text"] as? String
            else { return nil }
            let from = message["from"] as? [String: Any]
            let name = (from?["first_name"] as? String) ?? (chat["title"] as? String) ?? "Người thân"
            return BotUpdate(updateID: item["update_id"] as? Int, chatID: chatID, name: name, text: text)
        }
    }

    // MARK: RelativeNotifier

    func checkToken() async throws -> BotIdentity {
        try Self.parseGetMe(await BotHTTP.perform(Self.getMeRequest(token: token), via: transport))
    }

    func send(text: String, location: RelativeMessage.Coordinate?, chatID: String) async throws {
        try Self.parseSend(await BotHTTP.perform(
            Self.sendMessageRequest(token: token, chatID: chatID, text: text), via: transport))
        if let location {
            try Self.parseSend(await BotHTTP.perform(
                Self.sendLocationRequest(token: token, chatID: chatID, location: location), via: transport))
        }
    }

    func fetchUpdates(after offset: Int?) async throws -> [BotUpdate] {
        try Self.parseUpdates(await BotHTTP.perform(
            Self.getUpdatesRequest(token: token, offset: offset), via: transport))
    }
}
