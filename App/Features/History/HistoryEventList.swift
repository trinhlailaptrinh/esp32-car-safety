import SwiftUI

/// Dòng thời gian sự kiện: mới nhất trên cùng, mỗi loại một dấu hình dạng kèm chữ, không dựa vào màu.
struct HistoryEventList: View {
    let events: [HistoryEntry]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sự kiện").font(Theme.title(.title3)).foregroundStyle(Theme.Palette.text)
                Spacer(minLength: Theme.spacing)
                Text("NHẬT KÝ: đọc từ thiết bị khi nối lại")
                    .font(Theme.body(.caption))
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .multilineTextAlignment(.trailing)
            }
            if events.isEmpty {
                Text("Khoảng này chưa có sự kiện.")
                    .font(Theme.body())
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .accessibilityIdentifier("history-no-events")
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(events) { HistoryEventRow(entry: $0, now: now) }
                }
            }
        }
    }
}

private struct HistoryEventRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: HistoryEntry
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: Theme.spacing) {
            Text(HistoryEventText.clock(entry.at, now: now))
                .font(Theme.numeric(.subheadline))
                .foregroundStyle(Theme.Palette.secondaryText)
                .fixedSize()
            HistoryEventMarkView(mark: entry.mark, filled: entry.code == HistoryAppEvent.linkRestored)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.spacing / 3) { title; value }
            } else {
                title
                Spacer(minLength: Theme.spacing / 2)
                value
            }
        }
        .padding(.vertical, Theme.spacing / 2)
        .frame(minHeight: Theme.minTapSize, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        // Chữ dài xuống dòng, không đẩy giờ hay giá trị ra ngoài
        HStack(alignment: .firstTextBaseline, spacing: Theme.spacing / 2) {
            Text(entry.title)
                .font(Theme.body())
                .foregroundStyle(Theme.Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            if entry.fromDeviceLog { logTag }
        }
    }

    @ViewBuilder private var value: some View {
        if let detail = entry.detail {
            Text(detail).font(Theme.numeric(.subheadline)).foregroundStyle(Theme.Palette.text)
        }
    }

    private var logTag: some View {
        Text("NHẬT KÝ")
            .font(Theme.numeric(.caption2))
            .foregroundStyle(Theme.Palette.secondaryText)
            .fixedSize()
            .padding(.horizontal, Theme.spacing / 3)
            .padding(.vertical, 1)
            .overlay { RoundedRectangle(cornerRadius: Theme.radius / 3).stroke(Theme.Palette.secondaryText) }
    }
}

/// Dấu trên dòng thời gian, kèm đoạn đường dọc nối sang dòng dưới.
private struct HistoryEventMarkView: View {
    let mark: HistoryEventMark
    let filled: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Theme.Palette.secondaryText.opacity(0.5)).frame(width: 1)
                .padding(.vertical, -Theme.spacing / 2)
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .frame(width: 16, height: 16)
            .background(Theme.Palette.background)
            .padding(.top, 2)
        }
        .frame(width: 18)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let box = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
        let ink = GraphicsContext.Shading.color(Theme.Palette.text)
        let line = StrokeStyle(lineWidth: 1.5)
        switch mark {
        case .alarm: context.fill(triangle(in: box), with: ink)
        case .safe: context.stroke(triangle(in: box), with: ink, style: line)
        case .park: context.fill(Path(box), with: ink)
        case .power: context.fill(Path(ellipseIn: box.insetBy(dx: 1.5, dy: 1.5)), with: ink)
        case .service: context.fill(Path(box.insetBy(dx: 0, dy: box.height / 2 - 1)), with: ink)
        case .fault: context.fill(diamond(in: box), with: ink)
        case .unknown: context.stroke(diamond(in: box), with: ink, style: line)
        case .link:
            let circle = Path(ellipseIn: box)
            if filled { context.fill(circle, with: ink) } else { context.stroke(circle, with: ink, style: line) }
        }
    }

    private func triangle(in box: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: box.midX, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            path.closeSubpath()
        }
    }

    private func diamond(in box: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: box.midX, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
            path.addLine(to: CGPoint(x: box.midX, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX, y: box.midY))
            path.closeSubpath()
        }
    }
}
