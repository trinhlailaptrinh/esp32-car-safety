import CoreBluetooth

/// Hỏi quyền Bluetooth trước khi có mạch: iOS hiện hộp hỏi khi tạo CBCentralManager đầu tiên.
final class BluetoothPermission: NSObject, @preconcurrency CBCentralManagerDelegate {
    private var manager: CBCentralManager?
    private var waiters: [CheckedContinuation<PermissionState, Never>] = []

    static var current: PermissionState {
        #if targetEnvironment(simulator)
        .unavailable
        #else
        switch CBManager.authorization {
        case .notDetermined: .notAsked
        case .allowedAlways: .granted
        default: .denied
        }
        #endif
    }

    func request() async -> PermissionState {
        guard Self.current == .notAsked else { return Self.current }
        return await withCheckedContinuation { waiter in
            waiters.append(waiter)
            guard manager == nil else { return }
            // Không hỏi bật Bluetooth ở đây; bước nối tự báo khi Bluetooth đang tắt
            manager = CBCentralManager(delegate: self, queue: nil,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    func centralManagerDidUpdateState(_: CBCentralManager) {
        guard Self.current != .notAsked else { return }
        let done = waiters
        waiters = []
        manager = nil
        done.forEach { $0.resume(returning: Self.current) }
    }
}
