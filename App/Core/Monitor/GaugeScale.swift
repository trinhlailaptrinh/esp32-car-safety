import CoreGraphics
import Foundation

/// Thang đoạn 60/30/10 của mặt đồng hồ: 0 tới cảnh báo chiếm 60%, cảnh báo tới nguy hiểm 30%, phần trên 10%.
/// Nhờ vậy vạch cảnh báo của hai khí cùng độ cao, tạo một đường chân trời chung.
nonisolated struct GaugeScale: Equatable, Sendable {
    static let warnFraction = 0.6
    static let dangerFraction = 0.9

    static let co = GaugeScale(warn: 50, danger: 200)
    static let flammable = GaugeScale(warn: 1000, danger: 5000)

    let warn: Double
    let danger: Double

    /// Đỉnh thang: gấp đôi ngưỡng nguy hiểm, cao hơn nữa thì kim kẹt ở đỉnh.
    var top: Double { danger * 2 }

    /// Vị trí trên thang, 0 ở đáy, 1 ở đỉnh. Số âm hay không hợp lệ nằm ở đáy.
    func fraction(ppm: Double) -> Double {
        guard ppm.isFinite, ppm > 0 else { return ppm == .infinity ? 1 : 0 }
        if ppm <= warn { return ppm / warn * Self.warnFraction }
        if ppm <= danger {
            return Self.warnFraction + (ppm - warn) / (danger - warn) * (Self.dangerFraction - Self.warnFraction)
        }
        return min(1, Self.dangerFraction + (ppm - danger) / (top - danger) * (1 - Self.dangerFraction))
    }
}

/// Hai cung đối xứng, tính theo độ đồng hồ (0 ở 12 giờ, thuận chiều kim): trái 7 giờ lên 11 giờ, phải 5 giờ lên 1 giờ.
nonisolated enum GaugeArc: CaseIterable, Sendable {
    case left, right

    func clockDegrees(fraction: Double) -> Double {
        switch self {
        case .left: 210 + 120 * fraction
        case .right: 150 - 120 * fraction
        }
    }

    func point(fraction: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
        let radians = clockDegrees(fraction: fraction) * .pi / 180
        return CGPoint(x: center.x + radius * sin(radians), y: center.y - radius * cos(radians))
    }
}

/// Vạch khắc của một cung: 20 khoảng mỗi cung, 40 khoảng cả mặt số.
nonisolated struct GaugeTick: Equatable, Sendable {
    enum Kind: Sendable { case normal, warn, danger }

    let fraction: Double
    let kind: Kind

    static let all: [GaugeTick] = (0...20).map { index in
        let kind: Kind = index == 12 ? .warn : index >= 18 ? .danger : .normal
        return GaugeTick(fraction: Double(index) / 20, kind: kind)
    }
}
