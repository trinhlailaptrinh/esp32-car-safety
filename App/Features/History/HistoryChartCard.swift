import Charts
import SwiftUI

/// Thẻ biểu đồ: hai mép là thang vạch khắc của mặt đồng hồ, CO nét liền, khí cháy nét đứt.
/// Không có mẫu trong khoảng đang chọn thì hiện khung trống có chữ, không vẽ Chart rỗng.
struct HistoryChartCard: View {
    let snapshot: HistorySnapshot
    let isSimulated: Bool

    private let plotHeight: CGFloat = 250
    private let edgeWidth: CGFloat = 44

    var body: some View {
        VStack(spacing: Theme.spacing / 2) {
            HStack(alignment: .firstTextBaseline) {
                axisTitle("CO · ppm")
                Spacer(minLength: Theme.spacing / 2)
                if isSimulated { simulationTag }
                Spacer(minLength: Theme.spacing / 2)
                axisTitle("KHÍ CHÁY · ppm")
            }
            HStack(spacing: 0) {
                HistoryScaleEdge(side: .leading, scale: .co, latest: snapshot.points.last?.coFraction)
                    .frame(width: edgeWidth)
                plot.frame(maxWidth: .infinity)
                HistoryScaleEdge(side: .trailing, scale: .flammable, latest: snapshot.points.last?.flammableFraction)
                    .frame(width: edgeWidth)
            }
            .frame(height: plotHeight)
            HStack {
                ForEach(Array(snapshot.range.axisLabels.enumerated()), id: \.offset) { index, label in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(label).font(Theme.numeric(.caption2)).foregroundStyle(Theme.Palette.secondaryText)
                }
            }
            .padding(.horizontal, edgeWidth)
            .accessibilityHidden(true)
            Text("ppm là ước lượng, không phải số đo chính xác.")
                .font(Theme.body(.caption))
                .foregroundStyle(Theme.Palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .themeCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.spokenSummary)
        .accessibilityIdentifier(snapshot.points.isEmpty ? "history-chart-empty" : "history-chart")
    }

    private func axisTitle(_ text: String) -> some View {
        Text(text).font(Theme.numeric(.caption2)).foregroundStyle(Theme.Palette.secondaryText)
    }

    private var simulationTag: some View {
        Label("ĐANG MÔ PHỎNG", systemImage: "play.rectangle")
            .labelStyle(.titleOnly)
            .font(Theme.numeric(.caption2))
            .foregroundStyle(Theme.Palette.text)
            .padding(.horizontal, Theme.spacing / 2)
            .padding(.vertical, 2)
            .overlay { RoundedRectangle(cornerRadius: Theme.radius / 3).stroke(Theme.Palette.text, lineWidth: 1.5) }
            .accessibilityIdentifier("simulation-badge")
    }

    @ViewBuilder private var plot: some View {
        if snapshot.points.isEmpty {
            Text("CHƯA CÓ MẪU")
                .font(Theme.numeric(.caption))
                .foregroundStyle(Theme.Palette.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            chart
        }
    }

    private var chart: some View {
        let segments = snapshot.segments
        return Chart {
            RuleMark(y: .value("Ngưỡng cảnh báo", GaugeScale.warnFraction))
                .foregroundStyle(Theme.Palette.secondaryText)
                .lineStyle(StrokeStyle(lineWidth: 1))
            RuleMark(y: .value("Ngưỡng nguy hiểm", GaugeScale.dangerFraction))
                .foregroundStyle(Theme.Palette.secondaryText)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [1, 3]))
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                ForEach(segment, id: \.at) { point in
                    LineMark(x: .value("Giờ", point.at), y: .value("Khí cháy", point.flammableFraction),
                             series: .value("Đường", "flammable-\(index)"))
                        .foregroundStyle(Theme.Palette.secondaryText)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    LineMark(x: .value("Giờ", point.at), y: .value("CO", point.coFraction),
                             series: .value("Đường", "co-\(index)"))
                        .foregroundStyle(Theme.Palette.text)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                // Đoạn một mẫu không vẽ được đường
                if segment.count == 1, let only = segment.first {
                    PointMark(x: .value("Giờ", only.at), y: .value("CO", only.coFraction))
                        .foregroundStyle(Theme.Palette.text)
                        .symbolSize(16)
                }
            }
            if let peak = snapshot.peakCO, peak.ppm > 0 {
                PointMark(x: .value("Giờ", peak.at),
                          y: .value("CO", GaugeScale.co.fraction(ppm: Double(peak.ppm))))
                    .symbol(.triangle)
                    .symbolSize(40)
                    .foregroundStyle(Theme.Palette.text)
                    .annotation(position: .top, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text("▲ \(peak.ppm) ppm")
                            .font(Theme.numeric(.caption2))
                            .foregroundStyle(Theme.Palette.onAccent)
                            .padding(.horizontal, 4)
                            .background(Theme.Palette.accent, in: .rect(cornerRadius: Theme.radius / 3))
                    }
            }
        }
        .chartXScale(domain: snapshot.start...snapshot.end)
        .chartYScale(domain: 0.0...1.0)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame.map({ geometry[$0] }) {
                    ForEach(Array(snapshot.gaps.enumerated()), id: \.offset) { _, gap in
                        if let span = span(of: gap, proxy: proxy, frame: frame) {
                            HistoryGapHatch(gap: gap, now: snapshot.end)
                                .frame(width: span.width, height: frame.height)
                                .position(x: span.midX, y: frame.midY)
                        }
                    }
                }
            }
        }
    }

    private func span(of gap: HistoryGap, proxy: ChartProxy, frame: CGRect) -> CGRect? {
        guard let from = proxy.position(forX: max(gap.start, snapshot.start)),
              let to = proxy.position(forX: min(gap.end, snapshot.end)), to > from else { return nil }
        return CGRect(x: frame.minX + from, y: frame.minY, width: to - from, height: frame.height)
    }
}

/// Khoảng không có mẫu: gạch chéo để không bị đọc thành "khí bằng 0".
private struct HistoryGapHatch: View {
    let gap: HistoryGap
    let now: Date

    private let minWidthForLabel: CGFloat = 90

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                var lines = Path()
                var x = -size.height
                while x < size.width {
                    lines.move(to: CGPoint(x: x, y: size.height))
                    lines.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += 8
                }
                context.stroke(lines, with: .color(Theme.Palette.secondaryText.opacity(0.3)), lineWidth: 0.5)
            }
            if geometry.size.width >= minWidthForLabel {
                VStack(spacing: 0) {
                    Text("KHÔNG CÓ MẪU")
                    Text("\(HistoryEventText.clock(gap.start, now: now))–\(HistoryEventText.clock(gap.end, now: now))")
                }
                .font(Theme.numeric(.caption2))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .foregroundStyle(Theme.Palette.secondaryText)
                .padding(2)
                .background(Theme.Palette.surface)
                .position(x: geometry.size.width / 2, y: geometry.size.height * 0.75)
            }
        }
    }
}

/// Mép thang đo vẽ tay, vạch trùng độ cao đường ngưỡng trong biểu đồ; kim ngắn ở số mới nhất.
private struct HistoryScaleEdge: View {
    let side: HorizontalEdge
    let scale: GaugeScale
    let latest: Double?

    var body: some View {
        Canvas { context, size in
            for tick in GaugeTick.all {
                let length: CGFloat = tick.kind == .normal ? 6 : 12
                let width: CGFloat = tick.kind == .normal ? 0.75 : 2
                drawMark(in: &context, size: size, fraction: tick.fraction, length: length, width: width,
                         color: tick.kind == .normal ? Theme.Palette.secondaryText : Theme.Palette.text)
            }
            label(scale.warn, fraction: GaugeScale.warnFraction, in: &context, size: size)
            label(scale.danger, fraction: GaugeScale.dangerFraction, in: &context, size: size)
            if let latest {
                drawMark(in: &context, size: size, fraction: latest, length: 20, width: 3, color: Theme.Palette.text)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Mép hơi cong như cung mặt đồng hồ: giữa thang lồi ra ngoài.
    private func outerX(fraction: Double, width: CGFloat) -> CGFloat {
        let bow = 5 * (1 - pow(2 * fraction - 1, 2))
        return side == .leading ? 6 - bow + 5 : width - 11 + bow
    }

    private func drawMark(in context: inout GraphicsContext, size: CGSize, fraction: Double, length: CGFloat,
                          width: CGFloat, color: Color) {
        let y = size.height * (1 - fraction)
        let x = outerX(fraction: fraction, width: size.width)
        var path = Path()
        path.move(to: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: side == .leading ? x + length : x - length, y: y))
        context.stroke(path, with: .color(color), lineWidth: width)
    }

    private func label(_ ppm: Double, fraction: Double, in context: inout GraphicsContext, size: CGSize) {
        let text = Text("\(Int(ppm))").font(Theme.numeric(.caption2)).foregroundStyle(Theme.Palette.secondaryText)
        let y = size.height * (1 - fraction) - 8
        let point = side == .leading ? CGPoint(x: size.width, y: y) : CGPoint(x: 0, y: y)
        context.draw(text, at: point, anchor: side == .leading ? .trailing : .leading)
    }
}
