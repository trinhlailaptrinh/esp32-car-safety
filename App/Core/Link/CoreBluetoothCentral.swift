import CoreBluetooth
import Foundation

/// UUID theo docs/GIAO_THUC_BLE.md.
private enum GATT {
    static let service = CBUUID(string: "7E1A0001-5A4E-4B8F-9C3D-2F6B1C0A7E01")
    static let status = CBUUID(string: "7E1A0002-5A4E-4B8F-9C3D-2F6B1C0A7E01")
    static let command = CBUUID(string: "7E1A0003-5A4E-4B8F-9C3D-2F6B1C0A7E01")
    static let log = CBUUID(string: "7E1A0004-5A4E-4B8F-9C3D-2F6B1C0A7E01")
}

/// Bản thật của `BLECentral`, chỉ dịch qua lại với CoreBluetooth. Hàng đợi `nil` nghĩa là gọi về luồng chính.
final class CoreBluetoothCentral: NSObject, BLECentral, @preconcurrency CBCentralManagerDelegate {
    private static let restoreIdentifier = "com.trinhlailaptrinh.xeantoan.central"

    var onEvent: ((BLEEvent) -> Void)?

    private var manager: CBCentralManager?
    private var wrappers: [UUID: CoreBluetoothPeripheral] = [:]

    var state: BLEAdapterState {
        #if targetEnvironment(simulator)
        // Simulator không có Bluetooth; không tạo CBCentralManager để khỏi kẹt ở trạng thái chưa biết
        .unsupported
        #else
        manager.map { Self.adapterState($0.state) } ?? .unknown
        #endif
    }

    func activate() {
        #if !targetEnvironment(simulator)
        guard manager == nil else { return }
        manager = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier])
        #endif
    }

    func scan() { manager?.scanForPeripherals(withServices: [GATT.service]) }
    func stopScan() { manager?.stopScan() }

    func retrievePeripheral(_ id: UUID) -> (any BLEPeripheral)? {
        manager?.retrievePeripherals(withIdentifiers: [id]).first.map(wrap)
    }

    func connect(_ peripheral: any BLEPeripheral) {
        guard let wrapped = peripheral as? CoreBluetoothPeripheral else { return }
        manager?.connect(wrapped.peripheral)
    }

    func cancel(_ peripheral: any BLEPeripheral) {
        guard let wrapped = peripheral as? CoreBluetoothPeripheral else { return }
        manager?.cancelPeripheralConnection(wrapped.peripheral)
    }

    private func wrap(_ peripheral: CBPeripheral) -> CoreBluetoothPeripheral {
        if let known = wrappers[peripheral.identifier], known.peripheral === peripheral { return known }
        let wrapped = CoreBluetoothPeripheral(peripheral) { [weak self] in self?.onEvent?($0) }
        wrappers[peripheral.identifier] = wrapped
        return wrapped
    }

    private static func adapterState(_ state: CBManagerState) -> BLEAdapterState {
        switch state {
        case .resetting: .resetting
        case .unsupported: .unsupported
        case .unauthorized: .unauthorized
        case .poweredOff: .poweredOff
        case .poweredOn: .poweredOn
        case .unknown: .unknown
        @unknown default: .unknown
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onEvent?(.stateChanged(Self.adapterState(central.state)))
    }

    func centralManager(_: CBCentralManager, willRestoreState dict: [String: Any]) {
        let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        onEvent?(.restored(peripherals.map(wrap)))
    }

    func centralManager(_: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData _: [String: Any], rssi _: NSNumber) {
        onEvent?(.discovered(wrap(peripheral)))
    }

    func centralManager(_: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onEvent?(.connected(wrap(peripheral)))
    }

    func centralManager(_: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error _: Error?) {
        onEvent?(.failedToConnect(wrap(peripheral)))
    }

    func centralManager(_: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error _: Error?) {
        onEvent?(.disconnected(wrap(peripheral)))
    }
}

final class CoreBluetoothPeripheral: NSObject, BLEPeripheral, @preconcurrency CBPeripheralDelegate {
    let peripheral: CBPeripheral

    private let emit: (BLEEvent) -> Void
    private var statusCharacteristic: CBCharacteristic?
    private var commandCharacteristic: CBCharacteristic?
    private var logCharacteristic: CBCharacteristic?

    var identifier: UUID { peripheral.identifier }

    var state: BLEPeripheralState {
        switch peripheral.state {
        case .connected: .connected
        case .connecting: .connecting
        default: .disconnected
        }
    }

    init(_ peripheral: CBPeripheral, emit: @escaping (BLEEvent) -> Void) {
        self.peripheral = peripheral
        self.emit = emit
        super.init()
        peripheral.delegate = self
    }

    func prepare() { peripheral.discoverServices([GATT.service]) }

    func subscribeStatus() {
        guard let statusCharacteristic else { return emit(.subscribed(self, ok: false)) }
        // Mạch khôi phục thường đã bật sẵn, không chắc iOS còn gọi lại nên báo xong luôn
        if statusCharacteristic.isNotifying { return emit(.subscribed(self, ok: true)) }
        peripheral.setNotifyValue(true, for: statusCharacteristic)
    }

    func readLog() {
        guard let logCharacteristic else { return emit(.logFrame(self, nil)) }
        peripheral.readValue(for: logCharacteristic)
    }

    func writeCommand(_ payload: Data) {
        guard let commandCharacteristic else { return emit(.commandWritten(self, ok: false)) }
        peripheral.writeValue(payload, for: commandCharacteristic, type: .withResponse)
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == GATT.service }) else {
            return emit(.prepared(self, ok: false))
        }
        peripheral.discoverCharacteristics([GATT.status, GATT.command, GATT.log], for: service)
    }

    func peripheral(_: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let characteristics = service.characteristics ?? []
        statusCharacteristic = characteristics.first { $0.uuid == GATT.status }
        commandCharacteristic = characteristics.first { $0.uuid == GATT.command }
        logCharacteristic = characteristics.first { $0.uuid == GATT.log }
        let complete = statusCharacteristic != nil && commandCharacteristic != nil && logCharacteristic != nil
        emit(.prepared(self, ok: error == nil && complete))
    }

    func peripheral(_: CBPeripheral, didUpdateNotificationStateFor _: CBCharacteristic, error: Error?) {
        emit(.subscribed(self, ok: error == nil))
    }

    func peripheral(_: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.uuid == GATT.log {
            emit(.logFrame(self, error == nil ? characteristic.value : nil))
        } else if characteristic.uuid == GATT.status, error == nil, let value = characteristic.value {
            emit(.statusFrame(self, value))
        }
    }

    func peripheral(_: CBPeripheral, didWriteValueFor _: CBCharacteristic, error: Error?) {
        emit(.commandWritten(self, ok: error == nil))
    }
}
