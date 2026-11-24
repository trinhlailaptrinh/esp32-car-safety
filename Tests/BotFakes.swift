import Foundation
@testable import App

/// Đường mạng giả: trả phản hồi đã soạn theo thứ tự, ghi lại yêu cầu đã gửi.
final class FakeBotTransport: BotTransport, @unchecked Sendable {
    var responses: [Result<BotResponse, Error>]
    private(set) var requests: [BotRequest] = []

    init(_ responses: [Result<BotResponse, Error>]) { self.responses = responses }

    static func ok(_ json: String, status: Int = 200) -> Result<BotResponse, Error> {
        .success(BotResponse(status: status, data: Data(json.utf8)))
    }

    func send(_ request: BotRequest) async throws -> BotResponse {
        requests.append(request)
        guard !responses.isEmpty else { throw URLError(.notConnectedToInternet) }
        return try responses.removeFirst().get()
    }
}

final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private var items: [String: String] = [:]
    func get(_ key: String) -> String? { items[key] }
    func set(_ value: String, for key: String) -> Bool { items[key] = value; return true }
    func remove(_ key: String) { items[key] = nil }
    func allKeys() -> [String] { Array(items.keys) }
}

func bodyJSON(_ request: BotRequest) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
}
