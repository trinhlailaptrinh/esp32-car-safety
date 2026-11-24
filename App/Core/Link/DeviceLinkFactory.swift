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

    /// Người dùng chọn mô phỏng thì lần mở sau vẫn mô phỏng, không dò mạch mà họ chưa có.
    static let simulationChosenKey = "device.simulationChosen"

    /// Mã rút ngắn thời gian mô phỏng: `-mockTimeScale 10` hay `MOCK_TIME_SCALE=10` cho mọi nhịp chạy nhanh 10 lần.
    /// Chỉ có tác dụng khi đang chạy mô phỏng. Giá trị sai, nhỏ hơn 1 hay không phải số thì giữ 1; trần 100.
    static func timeScale(arguments: [String], environment: [String: String]) -> Double {
        guard wantsSimulation(arguments: arguments, environment: environment) else { return 1 }
        var raw = environment["MOCK_TIME_SCALE"]
        if let index = arguments.firstIndex(of: "-mockTimeScale"), index + 1 < arguments.count {
            raw = arguments[index + 1]
        }
        guard let raw, let value = Double(raw), value.isFinite, value >= 1 else { return 1 }
        return min(value, 100)
    }

    /// Cách chờ của mô phỏng: nhịp một giây ngắn lại `scale` lần.
    static func scaledSleeper(_ scale: Double) -> SimulatedLink.Sleeper {
        if scale <= 1 { return SimulatedLink.realTime }
        let factor = scale
        return { @Sendable (duration: Duration) async throws -> Void in
            try await Task.sleep(for: duration / factor)
        }
    }

    static func make(arguments: [String] = ProcessInfo.processInfo.arguments,
                     environment: [String: String] = ProcessInfo.processInfo.environment,
                     simulationChosen: Bool = false) -> any DeviceLink {
        guard simulationChosen || wantsSimulation(arguments: arguments, environment: environment) else {
            return BluetoothLink(central: CoreBluetoothCentral())
        }
        let scale = timeScale(arguments: arguments, environment: environment)
        return SimulatedLink(sleeper: scaledSleeper(scale))
    }

    /// Người thân giả cho UI test: `-mockRelative` gieo một người thân đã nối bot Telegram giả,
    /// vì hộp chọn danh bạ của hệ thống không tự động hoá được.
    static func wantsMockRelative(arguments: [String], environment: [String: String]) -> Bool {
        wantsSimulation(arguments: arguments, environment: environment)
            && (arguments.contains("-mockRelative") || environment["MOCK_RELATIVE"] == "1")
    }

    /// `-uiTestReset`: xoá trạng thái Báo người thân còn lại từ lần chạy trước. Chỉ khi mô phỏng.
    static func wantsUITestReset(arguments: [String], environment: [String: String]) -> Bool {
        wantsSimulation(arguments: arguments, environment: environment)
            && (arguments.contains("-uiTestReset") || environment["UI_TEST_RESET"] == "1")
    }
}
