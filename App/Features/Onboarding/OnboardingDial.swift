import SwiftUI

/// Mặt đồng hồ của Bắt đầu lần đầu: cùng thang với màn Giám sát, hai kim nằm thấp, giữa là việc của bước này.
struct OnboardingDial: View {
    let screen: OnboardingScreen
    /// 0...1 lần dò hiện tại, chạy thành vòng mảnh ở mép.
    var progress: Double = 0

    private var codeStroke: StrokeStyle {
        if case .code(failed: true) = screen.dialCenter { return StrokeStyle(lineWidth: 2, dash: [5, 4]) }
        return StrokeStyle(lineWidth: 1)
    }

    private var needleStyle: StrokeStyle { StrokeStyle(lineWidth: 5, lineCap: .round) }

    var body: some View {
        ZStack {
            Circle().fill(Theme.Palette.surface)
            scale
            NeedleShape(fraction: 0, arc: .left).stroke(Theme.Palette.text, style: needleStyle)
            NeedleShape(fraction: 0, arc: .right).stroke(Theme.Palette.text, style: needleStyle)
            if progress > 0 {
                Circle().trim(from: 0, to: progress)
                    .stroke(Theme.Palette.text, lineWidth: 2)
                    .rotationEffect(.degrees(-90))
                    .padding(Theme.spacing / 3)
                    .animation(Theme.animation, value: progress)
            }
            VStack(spacing: Theme.spacing) {
                Text(screen.dialTop).font(Theme.numeric(.subheadline).weight(.semibold)).tracking(2)
                center
                Text(screen.dialBottom).font(Theme.numeric(.caption)).tracking(1.5)
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
            .foregroundStyle(Theme.Palette.text)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .padding(Theme.spacing * 4.5)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: Theme.minTapSize * 8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("onboarding-dial")
    }

    private var accessibilityText: String {
        guard case .code = screen.dialCenter else { return "\(screen.dialTop). \(screen.dialBottom)" }
        let digits = OnboardingFlow.pairingCode.map(String.init).joined(separator: " ")
        return "\(screen.dialTop). Mã ghép đôi \(digits)"
    }

    @ViewBuilder private var center: some View {
        switch screen.dialCenter {
        case .symbol(let name):
            Image(systemName: name).symbolVariant(Theme.symbolVariant).font(Theme.title(.largeTitle))
        case .code:
            HStack(spacing: 0) {
                ForEach(Array(OnboardingFlow.pairingCode.enumerated()), id: \.offset) { index, digit in
                    Text(String(digit))
                        .font(Theme.numeric(.title).weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: Theme.minTapSize * 1.2)
                        .overlay(alignment: .leading) {
                            if index > 0 { Rectangle().fill(Theme.Palette.secondaryText.opacity(0.4)).frame(width: 0.5) }
                        }
                }
            }
            .background(Theme.Palette.background, in: .rect(cornerRadius: Theme.radius / 2))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius / 2).stroke(Theme.Palette.text, style: codeStroke))
        case .noDevice:
            // Hình thiết bị trống của ca không thấy thiết bị
            Capsule().stroke(Theme.Palette.text, lineWidth: 4)
                .frame(width: Theme.minTapSize, height: Theme.minTapSize * 1.7)
                .overlay(Circle().fill(Theme.Palette.text).frame(width: Theme.spacing))
        }
    }

    private var scale: some View {
        let labelFont = Theme.numeric(.caption2), ink = Theme.Palette.text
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
            context.draw(Text("CO").font(labelFont).foregroundStyle(ink),
                         at: GaugeArc.left.point(fraction: 0.25, center: center, radius: radius - 32))
            context.draw(Text("KHÍ CHÁY").font(labelFont).foregroundStyle(ink),
                         at: GaugeArc.right.point(fraction: 0.25, center: center, radius: radius - 48))
        }
    }
}

/// Năm đèn báo của năm bước. Đèn có hình và chữ riêng nên không chỉ dựa vào màu.
struct OnboardingStepStrip: View {
    let current: OnboardingStep
    let isProblem: Bool

    var body: some View {
        HStack(spacing: 0) {
            ForEach(OnboardingStep.allCases, id: \.self) { lamp($0) }
        }
        .padding(.vertical, Theme.spacing / 2)
        .padding(.horizontal, Theme.spacing / 4)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.secondaryText.opacity(0.3)))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func lamp(_ step: OnboardingStep) -> some View {
        let done = step.rawValue < current.rawValue, isCurrent = step == current, problem = isCurrent && isProblem
        return VStack(spacing: Theme.spacing / 3) {
            Image(systemName: problem ? "xmark" : step.symbol)
                .symbolVariant(Theme.symbolVariant)
                .font(Theme.body(.subheadline))
                .foregroundStyle(done ? Theme.Palette.onAccent : isCurrent ? Theme.Palette.text : Theme.Palette.secondaryText)
                .frame(width: Theme.minTapSize, height: Theme.minTapSize * 0.65)
                .background(done ? Theme.Palette.accent : .clear, in: .rect(cornerRadius: Theme.radius / 2))
                .overlay {
                    if !done {
                        RoundedRectangle(cornerRadius: Theme.radius / 2)
                            .stroke(isCurrent ? Theme.Palette.text : Theme.Palette.secondaryText.opacity(0.5),
                                    style: StrokeStyle(lineWidth: isCurrent ? 2 : 1, dash: problem ? [4, 3] : []))
                    }
                }
            Text(step.name)
                .font(Theme.numeric(.caption2).weight(isCurrent ? .bold : .regular))
                .foregroundStyle(isCurrent ? Theme.Palette.text : Theme.Palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step.name): \(done ? "đã xong" : isCurrent ? (problem ? "có lỗi" : "đang làm") : "chưa tới")")
    }
}
