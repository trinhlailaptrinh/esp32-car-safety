import Foundation

/// Lỗi khi nói chuyện với bot, phân loại để màn hình nói lời thường (docs/BAO_NGUOI_THAN_BOT.md mục 4).
nonisolated enum BotError: Error, Equatable, Sendable {
    /// Token sai hoặc đã thu hồi.
    case invalidToken
    /// Người thân đã chặn bot, hoặc bot không được phép gửi tới chat này.
    case blocked
    /// Mất mạng, hết giờ, không tới được máy chủ.
    case network
    /// Quá tốc độ hoặc hạn mức: chờ rồi thử lại.
    case rateLimited
    /// Telegram: đang có webhook nên getUpdates không chạy.
    case webhookActive
    case server(Int)
    /// Phản hồi không đúng dạng.
    case badResponse

    var message: String {
        switch self {
        case .invalidToken: "Token không đúng hoặc đã bị thu hồi. Hãy dán lại token."
        case .blocked: "Không gửi được: người thân đã chặn bot hoặc chưa nhắn với bot."
        case .network: "Không có mạng hoặc không tới được máy chủ. Hãy thử lại."
        case .rateLimited: "Gửi quá nhanh hoặc hết hạn mức. Hãy chờ một lúc rồi thử lại."
        case .webhookActive: "Bot đang bị đặt chế độ khác. Hãy thử lại sau ít phút."
        case .server: "Máy chủ bot đang lỗi. Hãy thử lại sau."
        case .badResponse: "Phản hồi từ bot không đọc được. Hãy thử lại."
        }
    }
}

/// Yêu cầu HTTP đã dựng sẵn (hàm thuần, test không cần mạng). `url` chứa token: không ghi log.
nonisolated struct BotRequest: Equatable, Sendable {
    var url: URL
    var body: Data
}

nonisolated struct BotResponse: Equatable, Sendable {
    var status: Int
    var data: Data
}

/// Đường gọi mạng; bản thật dùng URLSession, test dùng bản giả.
nonisolated protocol BotTransport: Sendable {
    func send(_ request: BotRequest) async throws -> BotResponse
}

nonisolated struct URLSessionBotTransport: BotTransport {
    func send(_ request: BotRequest) async throws -> BotResponse {
        var req = URLRequest(url: request.url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = request.body
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: req)
        guard let http = response as? HTTPURLResponse else { throw BotError.badResponse }
        return BotResponse(status: http.statusCode, data: data)
    }
}

nonisolated struct BotIdentity: Equatable, Sendable {
    var id: String
    /// Tên hiện cho người dùng.
    var name: String
    /// Telegram: tên người dùng của bot, để dựng link t.me.
    var username: String?
}

/// Một tin người thân nhắn cho bot.
nonisolated struct BotUpdate: Equatable, Sendable {
    var updateID: Int?
    var chatID: String
    var name: String
    var text: String
}

nonisolated protocol RelativeNotifier: Sendable {
    var platform: RelativeMessage.Platform { get }
    /// getMe: kiểm token và lấy tên bot.
    func checkToken() async throws -> BotIdentity
    /// Telegram gửi chữ rồi ghim vị trí; Zalo không có ghim vị trí nên chỉ gửi chữ (đã có link bản đồ).
    func send(text: String, location: RelativeMessage.Coordinate?, chatID: String) async throws
    /// Đọc tin mới (getUpdates, không webhook). `offset`: update_id đã xử lý (Telegram).
    func fetchUpdates(after offset: Int?) async throws -> [BotUpdate]
}

nonisolated enum BotHTTP {
    enum Context { case token, send, read }

    static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    /// Mở phong bì `{ok, result, description, error_code}`; mã lỗi trong thân ưu tiên hơn mã HTTP.
    static func unwrap(_ response: BotResponse, context: Context) throws -> Any? {
        let object = (try? JSONSerialization.jsonObject(with: response.data)) as? [String: Any]
        let ok = object?["ok"] as? Bool
        if (200..<300).contains(response.status), ok == true { return object?["result"] ?? NSNull() }
        if (200..<300).contains(response.status), ok == nil { throw BotError.badResponse }
        let code = (object?["error_code"] as? Int) ?? response.status
        throw classify(code, context)
    }

    static func classify(_ code: Int, _ context: Context) -> BotError {
        switch code {
        case 401, 404: .invalidToken
        case 429: .rateLimited
        case 409: .webhookActive
        case 403, 422: .blocked
        case 400..<500:
            switch context {
            case .send: .blocked
            case .token: .invalidToken
            case .read: .server(code)
            }
        default: .server(code)
        }
    }

    /// Chạy một yêu cầu; mọi lỗi mạng gộp thành `.network`.
    static func perform(_ request: BotRequest, via transport: any BotTransport) async throws -> BotResponse {
        do {
            return try await transport.send(request)
        } catch let error as BotError {
            throw error
        } catch {
            throw BotError.network
        }
    }

    static func string(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }
}
