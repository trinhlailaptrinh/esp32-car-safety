import Foundation

/// Lệnh gửi xuống ESP32. Kiểu này không biểu diễn được mã lạ hay tham số ngoài miền.
nonisolated enum DeviceCommand: Equatable, Sendable {
    case setParked(Bool)
    /// Có báo "người" thì coi như đã kiểm tra xe; báo khí thì tắt tiếng 5 phút.
    case acknowledge
    case setGasSensor(Bool)
    case setRadar(Bool)
    case calibrate
    case setPlace(home: Bool)
    case setAutoPark(Bool)
    case testOutputs

    /// 2 byte ghi vào đặc tính Lệnh: mã lệnh, tham số.
    var payload: Data {
        switch self {
        case .setParked(let on): Data([1, on ? 1 : 0])
        case .acknowledge: Data([2, 0])
        case .setGasSensor(let on): Data([3, on ? 1 : 0])
        case .setRadar(let on): Data([4, on ? 1 : 0])
        case .calibrate: Data([5, 0])
        case .setPlace(let home): Data([6, home ? 1 : 0])
        case .setAutoPark(let on): Data([7, on ? 1 : 0])
        case .testOutputs: Data([8, 0])
        }
    }
}
