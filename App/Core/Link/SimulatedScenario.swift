import Foundation

/// Số đo mô phỏng tại một thời điểm, vai trò của cảm biến thật.
nonisolated struct SimulatedReading: Equatable, Sendable {
    var coPpm = 9.0
    var flammablePpm = 64.0
    var present = false
    var distanceCm = -1
    var gasFault = false
    var radarSilent = false
}

/// Các kịch bản demo của mục 9 trong đặc tả. Mỗi kịch bản chỉ mô tả thế giới quanh xe;
/// mức báo động do `SimulatedDevice` tự tính như firmware.
nonisolated enum SimulatedScenario: String, CaseIterable, Identifiable, Sendable {
    case normal, gasRising, gasDanger, forgottenPerson, critical, sensorFault, disconnected

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: "Bình thường"
        case .gasRising: "Khí tăng dần"
        case .gasDanger: "Khí nguy hiểm"
        case .forgottenPerson: "Người bị bỏ quên"
        case .critical: "Nguy cấp"
        case .sensorFault: "Cảm biến hỏng"
        case .disconnected: "Mất kết nối"
        }
    }

    /// Số giây xe đã đỗ khi kịch bản bắt đầu, `nil` là đang lái.
    /// Nguy cấp đỗ từ trước để demo không phải chờ hết 30 giây.
    var parkedForSec: Int? {
        switch self {
        case .forgottenPerson: 0
        case .critical: 30
        default: nil
        }
    }

    /// Giây thứ mấy thì mất kết nối.
    var disconnectsAtSec: Int? { self == .disconnected ? 5 : nil }

    func reading(atSec t: Int, personLeft: Bool) -> SimulatedReading {
        var r = SimulatedReading()
        switch self {
        case .normal, .disconnected:
            break
        case .gasRising:
            r.coPpm = min(10 + 5 * Double(t), 260)
            r.flammablePpm = min(64 + 10 * Double(t), 900)
        case .gasDanger:
            r.coPpm = 400
            r.flammablePpm = 2100
        case .forgottenPerson:
            r.present = !personLeft
        case .critical:
            r.coPpm = 400
            r.flammablePpm = 2100
            r.present = !personLeft
        case .sensorFault:
            r.gasFault = true
            r.radarSilent = true
        }
        if r.present { r.distanceCm = 85 }
        return r
    }
}
