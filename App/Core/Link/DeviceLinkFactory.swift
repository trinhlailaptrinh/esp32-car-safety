import Foundation

/// Liên kết không có thiết bị: lệnh nào cũng báo chưa nối.
final class NoDeviceLink: DeviceLink {
    let isSimulated = false
    let connection = LinkConnection.disconnected("Chưa nối thiết bị nào.")
    let latestStatus: DeviceStatus? = nil

    func start() {}
    func stop() {}

    func connectionUpdates() -> AsyncStream<LinkConnection> {
        let current = connection
        return AsyncStream { $0.yield(current); $0.finish() }
    }

    func statusUpdates() -> AsyncStream<DeviceStatus> { AsyncStream { $0.finish() } }

    func send(_ command: DeviceCommand) async throws { throw DeviceLinkError.notConnected }
    func readLog() async throws -> EventLog { throw DeviceLinkError.notConnected }
}

enum DeviceLinkFactory {
    /// Tham số chạy `-mockDevice` hoặc biến môi trường `MOCK_DEVICE=1` cho app vào thẳng mô phỏng.
    static func wantsSimulation(arguments: [String], environment: [String: String]) -> Bool {
        arguments.contains("-mockDevice") || environment["MOCK_DEVICE"] == "1"
    }

    static func make(arguments: [String] = ProcessInfo.processInfo.arguments,
                     environment: [String: String] = ProcessInfo.processInfo.environment) -> any DeviceLink {
        wantsSimulation(arguments: arguments, environment: environment)
            ? SimulatedLink() : BluetoothLink(central: CoreBluetoothCentral())
    }
}
