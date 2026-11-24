import Foundation

/// Bản giả của `RelativeNotifier` cho Thử Nghiệm Viên và test: không gọi mạng, ghi lại tin đã gửi.
nonisolated final class MockRelativeNotifier: RelativeNotifier, @unchecked Sendable {
    let platform: RelativeMessage.Platform
    var identity = BotIdentity(id: "1", name: "Bot thử", username: "bot_thu")
    var pending: [BotUpdate] = []
    var sendError: BotError?
    private(set) var sent: [(text: String, location: RelativeMessage.Coordinate?, chatID: String)] = []

    init(platform: RelativeMessage.Platform = .telegram) { self.platform = platform }

    func checkToken() async throws -> BotIdentity { identity }

    func send(text: String, location: RelativeMessage.Coordinate?, chatID: String) async throws {
        if let sendError { throw sendError }
        sent.append((text, location, chatID))
    }

    func fetchUpdates(after offset: Int?) async throws -> [BotUpdate] {
        let out = pending.filter { ($0.updateID ?? Int.max) > (offset ?? Int.min) }
        pending = []
        return out
    }
}
