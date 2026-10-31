import Foundation

nonisolated enum LinkConnection: Equatable, Sendable {
    case connecting
    case connected
    /// Còn kết nối nhưng mạch im quá lâu: số đang hiện có thể đã cũ.
    case signalLost
    /// Kèm câu giải thích cho người dùng.
    case disconnected(String)
    /// Mạch nói phiên bản giao thức khác, app không đọc dữ liệu của nó.
    case needsFirmwareUpdate
}

nonisolated enum DeviceLinkError: Error, Equatable {
    case notConnected
    case needsFirmwareUpdate
    case commandFailed
    case logUnreadable
}

/// Mọi màn hình làm việc với thiết bị qua giao diện này, không biết đầu kia là mạch thật hay mô phỏng.
protocol DeviceLink: AnyObject {
    /// Giao diện dùng cờ này để luôn hiện nhãn "Đang mô phỏng".
    var isSimulated: Bool { get }
    var connection: LinkConnection { get }
    var latestStatus: DeviceStatus? { get }

    func start()
    func stop()

    /// Mỗi lần gọi là một luồng riêng, nhận ngay giá trị hiện tại nếu có.
    func connectionUpdates() -> AsyncStream<LinkConnection>
    func statusUpdates() -> AsyncStream<DeviceStatus>

    /// Kết quả của lệnh xem qua khung trạng thái và nhật ký.
    func send(_ command: DeviceCommand) async throws
    func readLog() async throws -> EventLog
}

/// Phát một giá trị tới nhiều luồng đang nghe.
final class StreamHub<Element: Sendable> {
    private var listeners: [UUID: AsyncStream<Element>.Continuation] = [:]

    func stream(current: Element?) -> AsyncStream<Element> {
        let (stream, continuation) = AsyncStream<Element>.makeStream(bufferingPolicy: .bufferingNewest(32))
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        if let current { continuation.yield(current) }
        return stream
    }

    func yield(_ value: Element) {
        for listener in listeners.values { listener.yield(value) }
    }
}
