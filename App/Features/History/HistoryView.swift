import SwiftUI

/// Màn Lịch sử: chỉ đọc đúng nguồn đang dùng (thiết bị thật hoặc mô phỏng), không trộn hai nguồn.
struct HistoryView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @State private var range: HistoryRange = .day
    @State private var snapshot: HistorySnapshot?
    @State private var retries = 0

    private struct ReloadKey: Equatable {
        let range: HistoryRange
        let simulated: Bool
        let writes: Int
        let retries: Int
    }

    private var store: HistoryStore { monitor.historyFeed.store }
    private var failure: String? { store.failure ?? monitor.historyFeed.logFailure }
    private var state: HistoryScreenState {
        HistoryScreenState.resolve(snapshot: snapshot, reading: monitor.historyFeed.isReadingLog, failure: failure)
    }

    private var reloadKey: ReloadKey {
        ReloadKey(range: range, simulated: monitor.isSimulated,
                  writes: store.revision / range.refreshEveryWrites, retries: retries)
    }

    var body: some View {
        let state = state
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                header
                switch state {
                case .loading: loading
                case .failed(let message): failed(message)
                case .empty: empty
                case .content: content
                }
            }
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
        .safeAreaInset(edge: .bottom) { actions(for: state).background(Theme.Palette.background) }
        .task(id: reloadKey) {
            snapshot = store.snapshot(range: range, simulated: monitor.isSimulated, now: .now)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Lịch sử").font(Theme.title()).foregroundStyle(Theme.Palette.text)
            Spacer(minLength: Theme.spacing)
            VStack(alignment: .trailing, spacing: 0) {
                Text("Chỉ lưu trên máy")
                Text("10 giây · giữ 7 ngày")
            }
            .font(Theme.numeric(.caption))
            .foregroundStyle(Theme.Palette.secondaryText)
            .multilineTextAlignment(.trailing)
        }
    }

    // MARK: Đủ dữ liệu

    @ViewBuilder private var content: some View {
        if let snapshot {
            if let failure { failureLine(failure) }
            if monitor.historyFeed.isReadingLog { readingLine }
            peaks(snapshot)
            HistoryChartCard(snapshot: snapshot, isSimulated: monitor.isSimulated)
            rangePicker
            HistoryEventList(events: snapshot.events, now: snapshot.end)
                .padding(.top, Theme.spacing)
        }
    }

    private func peaks(_ snapshot: HistorySnapshot) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom) {
                peak("CO cao nhất", snapshot.peakCO, dashed: false, now: snapshot.end, leading: true,
                     style: .largeTitle)
                Spacer(minLength: Theme.spacing)
                peak("Khí cháy cao nhất", snapshot.peakFlammable, dashed: true, now: snapshot.end, leading: false,
                     style: .title2)
            }
            VStack(alignment: .leading, spacing: Theme.spacing) {
                peak("CO cao nhất", snapshot.peakCO, dashed: false, now: snapshot.end, leading: true,
                     style: .largeTitle)
                peak("Khí cháy cao nhất", snapshot.peakFlammable, dashed: true, now: snapshot.end, leading: true,
                     style: .title2)
            }
        }
    }

    private func peak(_ title: String, _ value: HistoryPeak?, dashed: Bool, now: Date, leading: Bool,
                      style: Font.TextStyle) -> some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: 2) {
            HStack(spacing: Theme.spacing / 2) {
                HistoryLegendLine(dashed: dashed)
                Text(title).font(Theme.body(.subheadline)).foregroundStyle(Theme.Palette.secondaryText)
            }
            Text(value.map { "\($0.ppm)" } ?? "— —")
                .font(Theme.numeric(style))
                .foregroundStyle(Theme.Palette.text)
            Text(value.map { "ppm ước lượng · \(HistoryEventText.clock($0.at, now: now))" } ?? "ppm ước lượng")
                .font(Theme.numeric(.caption))
                .foregroundStyle(Theme.Palette.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private var rangePicker: some View {
        HStack(spacing: 0) {
            ForEach(HistoryRange.allCases) { option in
                Button {
                    withAnimation(Theme.animation) { range = option }
                } label: {
                    Text(option.title)
                        .font(Theme.numeric(.subheadline))
                        .foregroundStyle(option == range ? Theme.Palette.onAccent : Theme.Palette.text)
                        .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                        .background(option == range ? Theme.Palette.accent : .clear,
                                    in: .rect(cornerRadius: Theme.radius))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == range ? .isSelected : [])
                .accessibilityIdentifier("history-range-\(option.rawValue)")
            }
        }
        .overlay { RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.secondaryText.opacity(0.5)) }
    }

    // MARK: Trống

    @ViewBuilder private var empty: some View {
        if let snapshot {
            peaks(snapshot)
            HistoryChartCard(snapshot: snapshot, isSimulated: monitor.isSimulated)
            VStack(alignment: .leading, spacing: Theme.spacing / 3) {
                Text("Chưa có mẫu nào.").font(Theme.title(.title3)).foregroundStyle(Theme.Palette.text)
                Text("Nối thiết bị để bắt đầu ghi, 10 giây một mẫu.")
                    .font(Theme.body())
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("history-empty")
        }
    }

    // MARK: Đang tải

    private var loading: some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            ForEach([CGFloat(64), 250, 44], id: \.self) { height in
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.Palette.secondaryText.opacity(0.12))
                    .frame(height: height)
            }
            readingLine
        }
        .accessibilityIdentifier("history-loading")
    }

    private var readingLine: some View {
        HStack(spacing: Theme.spacing / 2) {
            ProgressView()
            Text(monitor.historyFeed.isReadingLog ? "Đang đọc nhật ký thiết bị" : "Đang mở lịch sử trên máy")
                .font(Theme.body(.subheadline))
                .foregroundStyle(Theme.Palette.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Lỗi

    private func failed(_ message: String) -> some View {
        VStack(spacing: Theme.spacing) {
            Image(systemName: "exclamationmark.triangle")
                .symbolVariant(Theme.symbolVariant)
                .font(Theme.title(.title))
                .foregroundStyle(Theme.Palette.text)
                .accessibilityHidden(true)
            Text(message).font(Theme.title(.title3)).foregroundStyle(Theme.Palette.text)
            Text("Việc giám sát và báo động vẫn chạy bình thường.")
                .font(Theme.body())
                .foregroundStyle(Theme.Palette.secondaryText)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.spacing * 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history-failed")
    }

    /// Có dữ liệu rồi thì lỗi chỉ là một dòng, không che mất lịch sử.
    private func failureLine(_ message: String) -> some View {
        HStack(spacing: Theme.spacing / 2) {
            Image(systemName: "exclamationmark.triangle")
                .symbolVariant(Theme.symbolVariant)
                .accessibilityHidden(true)
            Text(message).font(Theme.body(.subheadline)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.spacing / 2)
            Button("Thử lại", action: retry)
                .font(Theme.body(.subheadline))
                .frame(minHeight: Theme.minTapSize)
        }
        .foregroundStyle(Theme.Palette.text)
        .themeHairline()
    }

    // MARK: Nút dưới đáy

    @ViewBuilder private func actions(for state: HistoryScreenState) -> some View {
        switch state {
        case .empty:
            VStack(spacing: Theme.spacing / 2) {
                // Mạch thật đang nối mà chưa có mẫu thì chỉ cần chờ khung đầu tiên, không cần nút
                if monitor.isSimulated || monitor.canRetryConnection {
                    Button("Nối thiết bị") { monitor.reconnect() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("history-connect")
                }
                if !monitor.isSimulated {
                    Button("Xem thử bằng bản Mô phỏng") { monitor.useSimulation() }
                        .font(Theme.body())
                        .frame(minHeight: Theme.minTapSize)
                        .accessibilityIdentifier("history-use-simulation")
                }
            }
            .padding(Theme.spacing)
        case .failed:
            Button("Thử lại", action: retry)
                .buttonStyle(PrimaryButtonStyle())
                .padding(Theme.spacing)
                .accessibilityIdentifier("history-retry")
        case .loading, .content:
            EmptyView()
        }
    }

    private func retry() {
        monitor.retryHistory()
        retries += 1
    }
}

/// Mẫu nét bên cạnh số cao nhất, cùng kiểu nét với đường trên biểu đồ.
private struct HistoryLegendLine: View {
    let dashed: Bool

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(path, with: .color(Theme.Palette.text),
                           style: StrokeStyle(lineWidth: dashed ? 1.5 : 2.5, dash: dashed ? [4, 3] : []))
        }
        .frame(width: 22, height: 4)
        .accessibilityHidden(true)
    }
}
