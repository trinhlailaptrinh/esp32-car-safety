import SwiftUI

/// Kim ở mép mặt số; là Shape để SwiftUI nội suy `fraction` khi số đo đổi.
nonisolated struct NeedleShape: Shape {
    var fraction: Double
    let arc: GaugeArc

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2 - 2
        var path = Path()
        path.move(to: arc.point(fraction: fraction, center: center, radius: radius))
        path.addLine(to: arc.point(fraction: fraction, center: center, radius: radius - 28))
        return path
    }
}

/// Mặt đồng hồ đôi: CO cung trái, khí cháy cung phải, chung đường chân trời ở mức cảnh báo.
struct GaugeDial: View {
    let summary: MonitorSummary

    private var inverted: Bool { summary.tone == .warning || summary.tone == .danger }
    private var face: Color { inverted ? Theme.Palette.accent : Theme.Palette.surface }
    private var ink: Color { inverted ? Theme.Palette.onAccent : Theme.Palette.text }

    private var fractions: (co: Double, gas: Double)? {
        switch summary.reading {
        case .live(let co, let gas), .stale(let co, let gas, _):
            (GaugeScale.co.fraction(ppm: Double(co)), GaugeScale.flammable.fraction(ppm: Double(gas)))
        case .unavailable: nil
        }
    }

    private var isOldOrMissing: Bool { if case .live = summary.reading { false } else { true } }

    var body: some View {
        ZStack {
            Circle().fill(face)
            scale
            needle(.left, fractions?.co ?? 0)
            needle(.right, fractions?.gas ?? 0)
            if let seconds = summary.mode?.countdownSec {
                Circle().trim(from: 0, to: min(1, Double(seconds) / 30))
                    .stroke(ink, lineWidth: 3).rotationEffect(.degrees(-90)).padding(4)
            }
            VStack(spacing: Theme.spacing / 3) {
                if let mode = summary.mode { Text(mode.title).font(Theme.body(.subheadline)) }
                Image(systemName: summary.symbol).symbolVariant(Theme.symbolVariant).font(Theme.title(.title))
                Text(summary.title).font(Theme.title(.title)).multilineTextAlignment(.center)
                    .lineLimit(3).minimumScaleFactor(0.4)
            }
            .foregroundStyle(ink).padding(72)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 520)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(.spring, value: fractions?.co)
        .animation(.spring, value: fractions?.gas)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenLabel(for: summary))
        .accessibilityIdentifier("monitor-dial")
    }

    /// Câu VoiceOver đọc: mức báo động rồi số đo ước lượng (hoặc lý do chưa có số đo).
    static func spokenLabel(for summary: MonitorSummary) -> String {
        let measure: String
        switch summary.reading {
        case .live(let co, let flammable):
            measure = "CO ước lượng \(co) ppm, khí cháy ước lượng \(flammable) ppm"
        case .stale(let co, let flammable, let note):
            measure = "Số đo cũ: CO ước lượng \(co) ppm, khí cháy ước lượng \(flammable) ppm. \(note)"
        default:
            measure = "Chưa có số đo"
        }
        return "Mặt đồng hồ: \(summary.title). \(measure)"
    }

    private func needle(_ arc: GaugeArc, _ fraction: Double) -> some View {
        NeedleShape(fraction: fraction, arc: arc)
            .stroke(ink, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: isOldOrMissing ? [3, 7] : []))
    }

    private var scale: some View {
        let labelFont = Theme.numeric(.caption2), ink = self.ink
        return Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2), radius = min(size.width, size.height) / 2 - 6
            for arc in GaugeArc.allCases {
                for tick in GaugeTick.all {
                    var path = Path()
                    path.move(to: arc.point(fraction: tick.fraction, center: center, radius: radius))
                    path.addLine(to: arc.point(fraction: tick.fraction, center: center,
                                               radius: radius - (tick.kind == .normal ? 8 : 16)))
                    let width: CGFloat = tick.kind == .danger ? 4 : tick.kind == .warn ? 3 : 1
                    context.stroke(path, with: .color(ink), lineWidth: width)
                }
            }
            var horizon = Path()
            horizon.move(to: GaugeArc.left.point(fraction: 0.6, center: center, radius: radius - 16))
            horizon.addLine(to: GaugeArc.right.point(fraction: 0.6, center: center, radius: radius - 16))
            context.stroke(horizon, with: .color(ink.opacity(0.3)), lineWidth: 1)

            func label(_ text: String, _ arc: GaugeArc, _ fraction: Double, inset: CGFloat) {
                context.draw(Text(text).font(labelFont).foregroundStyle(ink),
                             at: arc.point(fraction: fraction, center: center, radius: radius - inset))
            }
            label("50", .left, GaugeScale.warnFraction, inset: 32)
            label("200", .left, GaugeScale.dangerFraction, inset: 32)
            label("1000", .right, GaugeScale.warnFraction, inset: 36)
            label("5000", .right, GaugeScale.dangerFraction, inset: 36)
            label("CO", .left, 0.25, inset: 32)
            label("KHÍ CHÁY", .right, 0.25, inset: 48)
        }
    }
}
