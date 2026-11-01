import SwiftUI

/// Vạch khắc quanh mặt đồng hồ, dùng chung cho màn báo động và màn Người thân.
nonisolated struct DialTicks: Shape {
    var count: Int
    var from: Angle
    var to: Angle
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard count > 1 else { return path }
        let center = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2
        let step = (to.radians - from.radians) / Double(count - 1)
        for index in 0..<count {
            let angle = from.radians + step * Double(index)
            let unit = CGPoint(x: cos(angle), y: sin(angle))
            path.move(to: CGPoint(x: center.x + unit.x * radius, y: center.y + unit.y * radius))
            path.addLine(to: CGPoint(x: center.x + unit.x * (radius - length), y: center.y + unit.y * (radius - length)))
        }
        return path
    }
}
