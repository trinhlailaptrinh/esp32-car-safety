import SwiftUI

/// Màn Nguyên lý cho buổi trình bày: hình vẽ cách đo, thuật toán chống báo nhầm, số trực tiếp và giới hạn.
struct PrincipleView: View {
    @Environment(VehicleMonitor.self) private var monitor

    var body: some View {
        let live = PrincipleLive(status: monitor.status, connection: monitor.connection)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing * 1.5) {
                header(live)
                AlgorithmSection()
                gasSection(live).themeHairline(alignment: .top)
                radarSection(live).themeHairline(alignment: .top)
                limits
                if case .unavailable(_, let headline, let detail, let canRetry) = live.state {
                    unavailableNotice(headline, detail, canRetry: canRetry)
                }
            }
            .foregroundStyle(Theme.Palette.text)
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
    }

    private func header(_ live: PrincipleLive) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Nguyên lý").font(Theme.title())
            Spacer(minLength: Theme.spacing)
            if let badge = badge(live) {
                Text(badge).themeSectionHeader().foregroundStyle(Theme.Palette.text)
                    .padding(.horizontal, Theme.spacing).padding(.vertical, Theme.spacing / 2)
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius / 2).stroke(Theme.Palette.text, lineWidth: 2))
                    .accessibilityIdentifier("principle-badge")
            }
        }
    }

    private func badge(_ live: PrincipleLive) -> String? {
        if case .unavailable(let badge, _, _, _) = live.state { return badge }
        return monitor.isSimulated ? "Đang mô phỏng" : nil
    }

    // MARK: - MQ9

    private func gasSection(_ live: PrincipleLive) -> some View {
        var ratio: Double?
        var values: (co: String, gas: String, note: String) = ("--", "--", "")
        switch live.state {
        case .live(.reading(let r, let co, let gas, let recomputed), _, _):
            ratio = r
            let computed = recomputed.map { "\($0) ppm" } ?? "--"
            values = ("\(co)", "\(gas)",
                      "Rs/R0 = \(PrincipleLive.decimal(r, digits: 2)) → 599,65 × (\(PrincipleLive.decimal(r, digits: 2)))^−2,244 ≈ \(computed)")
        case .live(.unavailable(let text), _, _): values.note = text
        case .unavailable: break
        }
        return VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("MQ9 · Đo khí").themeSectionHeader().padding(.top, Theme.spacing)
            Text("Khí bám vào lớp thiếc oxit nung nóng làm điện trở Rs giảm. Rs càng nhỏ so với R0 (lúc không khí sạch) thì khí càng nhiều.")
                .font(Theme.body(.subheadline)).foregroundStyle(Theme.Palette.secondaryText)
            Text(PrincipleContent.formula).font(Theme.numeric(.subheadline).weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: Theme.spacing) {
                    ResistanceBars(ratio: ratio).frame(height: 72)
                    gasNumbers(values.co, values.gas)
                }
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    ResistanceBars(ratio: ratio).frame(height: 72)
                    gasNumbers(values.co, values.gas)
                }
            }
            if !values.note.isEmpty {
                Text(values.note).font(Theme.numeric(.caption)).foregroundStyle(Theme.Palette.secondaryText)
                    .accessibilityIdentifier("principle-ratio")
            }
            Text("ppm là ước lượng.").font(Theme.body(.caption)).foregroundStyle(Theme.Palette.secondaryText)
        }
    }

    private func gasNumbers(_ co: String, _ gas: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spacing / 2) {
            liveNumber("CO", co, unit: "ppm")
            liveNumber("Cháy", gas, unit: "ppm")
        }
        .fixedSize()
    }

    private func liveNumber(_ label: String, _ value: String, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).themeSectionHeader()
            Text(value).font(Theme.numeric(.title).weight(.bold)).themeNumeric().contentTransition(.numericText())
            if !unit.isEmpty { Text(unit).font(Theme.numeric(.caption)).foregroundStyle(Theme.Palette.secondaryText) }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Radar

    private func radarSection(_ live: PrincipleLive) -> some View {
        var person = "--", distance: String?, present = false
        if case .live(_, let p, let d) = live.state { person = p; distance = d; present = p == "Có" }
        return VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("Radar 24 GHz · Nhịp thở").themeSectionHeader().padding(.top, Theme.spacing)
            Text("Ngực phồng xẹp vài mm khi thở làm sóng dội về lệch đi, nên radar thấy cả người ngồi yên. Thấy người liên tục \(PrincipleContent.personConfirmSec) giây thì báo.")
                .font(Theme.body(.subheadline)).foregroundStyle(Theme.Palette.secondaryText)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: Theme.spacing) {
                    BreathWave(active: present).frame(height: 64)
                    radarNumbers(person, distance)
                }
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    BreathWave(active: present).frame(height: 64)
                    radarNumbers(person, distance)
                }
            }
        }
    }

    private func radarNumbers(_ person: String, _ distance: String?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            liveNumber("Người", person, unit: "")
            if let distance { Text(distance).font(Theme.numeric(.subheadline)).themeNumeric() }
        }
        .fixedSize()
        .accessibilityIdentifier("principle-person")
    }

    // MARK: - Giới hạn và lỗi

    private var limits: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("Giới hạn").themeSectionHeader().foregroundStyle(Theme.Palette.onAccent)
            ForEach(PrincipleContent.limits, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: Theme.spacing / 2) {
                    Image(systemName: "pause.fill").font(Theme.body(.caption)).accessibilityHidden(true)
                    Text(line).font(Theme.body()).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(Theme.Palette.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.spacing * 1.5)
        .background(Theme.Palette.accent, in: .rect(cornerRadius: Theme.radius))
        .padding(.top, Theme.spacing)
    }

    private func unavailableNotice(_ headline: String, _ detail: String, canRetry: Bool) -> some View {
        HStack(spacing: Theme.spacing) {
            Image(systemName: "antenna.radiowaves.left.and.right.slash").font(Theme.title(.title3))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).font(Theme.body(.headline))
                Text(detail).font(Theme.body(.footnote)).foregroundStyle(Theme.Palette.secondaryText)
            }
            Spacer(minLength: 0)
            if canRetry {
                Button("Thử lại") { monitor.reconnect() }.buttonStyle(PrimaryButtonStyle()).fixedSize()
            }
        }
        .padding(Theme.spacing)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.text, lineWidth: 2))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Thuật toán chống báo nhầm

/// Thang khắc như mép đồng hồ Giám sát, cạnh bốn bước thời gian và dải trễ 20%.
private struct AlgorithmSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            Text("Chống báo nhầm").themeSectionHeader()
            HStack(alignment: .top, spacing: Theme.spacing) {
                HysteresisScale().frame(width: 72).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    ForEach(PrincipleContent.steps, id: \.title) { step in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.spacing / 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(step.value)").font(Theme.numeric(.largeTitle).weight(.light))
                                Text(step.unit).font(Theme.numeric(.headline))
                            }
                            .frame(minWidth: 64, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title).themeSectionHeader().foregroundStyle(Theme.Palette.text)
                                Text(step.detail).font(Theme.body(.subheadline))
                                    .foregroundStyle(Theme.Palette.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: Theme.spacing / 2) {
                        Text("Trễ \(PrincipleContent.hysteresisPercent)%").font(Theme.numeric(.headline).weight(.bold))
                        Text(PrincipleContent.hysteresisText).font(Theme.body(.footnote))
                            .foregroundStyle(Theme.Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, Theme.spacing / 2)
                    .themeHairline(alignment: .top)
                    .themeHairline(alignment: .bottom)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("CO và khí cháy chung thang 60/30/10. Vạch đôi là nguy hiểm.")
                .font(Theme.body(.footnote)).foregroundStyle(Theme.Palette.secondaryText)
        }
    }
}

/// Cung vạch khắc: vạch báo (liền) và vạch hạ thấp hơn 20% (đứt), vùng nguy hiểm vạch đôi.
private struct HysteresisScale: View {
    var body: some View {
        let font = Theme.numeric(.caption2).weight(.bold)
        Canvas { context, size in
            let ink = GraphicsContext.Shading.color(Theme.Palette.text)
            let count = 40
            let warn = 0.6, release = warn * (1 - Double(PrincipleContent.hysteresisPercent) / 100), danger = 0.9
            func y(_ fraction: Double) -> CGFloat { size.height * (1 - fraction) }
            for i in 0...count {
                let f = Double(i) / Double(count)
                // Cong nhẹ như một đoạn mép mặt đồng hồ
                let bend = size.width * 0.35 * pow(abs(f - 0.5) * 2, 2)
                let long = i % 5 == 0
                var path = Path()
                path.move(to: CGPoint(x: bend, y: y(f)))
                path.addLine(to: CGPoint(x: bend + (long ? 18 : 10), y: y(f)))
                context.stroke(path, with: ink, lineWidth: f >= danger ? 3 : long ? 1.5 : 0.75)
            }
            var warnLine = Path()
            warnLine.move(to: CGPoint(x: 0, y: y(warn)))
            warnLine.addLine(to: CGPoint(x: size.width, y: y(warn)))
            context.stroke(warnLine, with: ink, lineWidth: 2)
            var releaseLine = Path()
            releaseLine.move(to: CGPoint(x: 0, y: y(release)))
            releaseLine.addLine(to: CGPoint(x: size.width, y: y(release)))
            context.stroke(releaseLine, with: ink, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            context.draw(Text("BÁO").font(font), at: CGPoint(x: size.width - 4, y: y(warn) - 10), anchor: .trailing)
            context.draw(Text("HẠ").font(font), at: CGPoint(x: size.width - 4, y: y(release) + 10), anchor: .trailing)
        }
        .frame(minHeight: 240)
    }
}

// MARK: - Hình vẽ cảm biến

/// Các vạch cao thấp như điện trở: khí càng nhiều (Rs/R0 càng nhỏ) thì vạch càng thấp; kim đánh dấu mức hiện tại.
private struct ResistanceBars: View {
    let ratio: Double?

    var body: some View {
        Canvas { context, size in
            let ink = Theme.Palette.text
            let count = 36
            let step = size.width / CGFloat(count)
            for i in 0..<count {
                let f = Double(i) / Double(count - 1)
                let height = size.height * (1 - 0.75 * f)
                var bar = Path()
                bar.move(to: CGPoint(x: CGFloat(i) * step + step / 2, y: size.height))
                bar.addLine(to: CGPoint(x: CGFloat(i) * step + step / 2, y: size.height - height))
                context.stroke(bar, with: .color(ink.opacity(ratio == nil ? 0.35 : 1)), lineWidth: 1)
            }
            guard let ratio, ratio > 0 else { return }
            // Rs/R0 từ 10 (sạch, trái) xuống 0,5 (nhiều khí, phải), theo thang log
            let position = min(1, max(0, (log10(10) - log10(ratio)) / (log10(10) - log10(0.5))))
            var needle = Path()
            let x = step / 2 + CGFloat(position) * (size.width - step)
            needle.move(to: CGPoint(x: x, y: size.height))
            needle.addLine(to: CGPoint(x: x, y: 0))
            context.stroke(needle, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Sóng nhịp thở: có người thì sóng phồng xẹp theo chu kỳ thở, không có thì gần như phẳng.
private struct BreathWave: View {
    let active: Bool

    var body: some View {
        Canvas { context, size in
            let count = 44
            let step = size.width / CGFloat(count)
            for i in 0..<count {
                let phase = Double(i) / Double(count) * 4 * .pi
                let amplitude = active ? 0.3 + 0.7 * abs(sin(phase)) : 0.12
                let height = size.height * amplitude
                var bar = Path()
                let x = CGFloat(i) * step + step / 2
                bar.move(to: CGPoint(x: x, y: (size.height - height) / 2))
                bar.addLine(to: CGPoint(x: x, y: (size.height + height) / 2))
                context.stroke(bar, with: .color(Theme.Palette.text.opacity(active ? 1 : 0.4)), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}
