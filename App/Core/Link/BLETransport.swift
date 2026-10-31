import Foundation

/// Tình trạng Bluetooth của iPhone.
nonisolated enum BLEAdapterState: Equatable, Sendable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn
}

nonisolated enum BLEPeripheralState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
}

/// Một mạch ở xa. Chi tiết GATT (UUID, tìm đặc tính) nằm trong bản CoreBluetooth.
protocol BLEPeripheral: AnyObject {
    var identifier: UUID { get }
    var state: BLEPeripheralState { get }

    /// Tìm service và ba đặc tính, xong báo `BLEEvent.prepared`.
    func prepare()
    /// Bật notify đặc tính Trạng thái, xong báo `BLEEvent.subscribed`. iOS hỏi mã ghép đôi ở bước này.
    func subscribeStatus()
    func readLog()
    func writeCommand(_ payload: Data)
}

/// Mọi tin từ Bluetooth, gửi trên luồng chính.
enum BLEEvent {
    case stateChanged(BLEAdapterState)
    /// iOS đánh thức app và trả lại các mạch đang giữ. Luôn tới trước `stateChanged`.
    case restored([any BLEPeripheral])
    case discovered(any BLEPeripheral)
    case connected(any BLEPeripheral)
    case failedToConnect(any BLEPeripheral)
    case disconnected(any BLEPeripheral)
    case prepared(any BLEPeripheral, ok: Bool)
    case subscribed(any BLEPeripheral, ok: Bool)
    case statusFrame(any BLEPeripheral, Data)
    /// `nil` khi đọc lỗi.
    case logFrame(any BLEPeripheral, Data?)
    case commandWritten(any BLEPeripheral, ok: Bool)
}

/// Lớp bọc CBCentralManager để `BluetoothLink` test được bằng bản giả.
protocol BLECentral: AnyObject {
    var onEvent: ((BLEEvent) -> Void)? { get set }
    var state: BLEAdapterState { get }

    /// Khởi động Bluetooth. Lần đầu iOS hỏi quyền nên không làm trong `init`.
    func activate()
    /// Dò theo service UUID của mạch.
    func scan()
    func stopScan()
    func retrievePeripheral(_ id: UUID) -> (any BLEPeripheral)?
    /// Kết nối treo: không hết hạn, iOS tự nối khi mạch vào tầm.
    func connect(_ peripheral: any BLEPeripheral)
    func cancel(_ peripheral: any BLEPeripheral)
}
