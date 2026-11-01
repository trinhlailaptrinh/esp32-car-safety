import SwiftUI

/// Hiệu chuẩn theo bước. Giao thức không có lệnh huỷ đo nên không có nút huỷ khi đang đo.
struct CalibrationView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @State private var session: CalibrationSession

    init(monitor: VehicleMonitor) {
        _session = State(initialValue: CalibrationSession(monitor: monitor))
    }

    private var stepIndex: Int {
        switch session.flow.step {
        case .ventilate: 1
        case .warmupCheck: 2
        case .running: 3
        case .result: 4
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                Text("Hiệu chuẩn giúp số CO ước lượng sát hơn. Chỉ làm ở nơi không khí sạch.")
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 0) {
                    stepRow(1, "Ra nơi thoáng", detail: "Ngoài trời hoặc cạnh cửa sổ mở, xa khói xe và bếp.")
                    stepRow(2, "Đã làm nóng", detail: warmupDetail)
                    stepRow(3, "Đang đo 2 giây", detail: "Giữ yên thiết bị, không xịt gì gần đó.")
                    stepRow(4, "Kết quả", detail: resultDetail)
                }
                if session.flow.step == .running { measuring }
                if let message = session.message {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .symbolVariant(Theme.symbolVariant)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themeCard()
                }
            }
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
        .font(Theme.body())
        .foregroundStyle(Theme.Palette.text)
        .navigationTitle("Hiệu chuẩn")
        .safeAreaInset(edge: .bottom) { action.padding(Theme.spacing).background(Theme.Palette.background) }
        .onChange(of: monitor.status) { Task { await session.tick() } }
    }

    // MARK: - Các bước

    private var warmupDetail: String {
        session.blocker?.text ?? "Cảm biến khí đã sẵn sàng."
    }

    private var resultDetail: String {
        guard case .result(let outcome) = session.flow.step else { return "Hiện ở đây khi đo xong." }
        switch outcome {
        case .success(let r0):
            return "Đã lưu. Điện trở chuẩn R0 = \(r0.formatted(.number.precision(.fractionLength(2)))) (ước lượng)."
        case .failed:
            return "Không đo được. Có thể không khí chưa sạch hoặc cảm biến chưa ổn định. Ra chỗ thoáng hơn rồi thử lại."
        case .timedOut:
            return "Quá 15 giây mà thiết bị chưa báo kết quả. Kiểm tra kết nối rồi thử lại."
        }
    }

    private func stepRow(_ index: Int, _ title: String, detail: String) -> some View {
        let done = index < stepIndex || (index == 4 && stepIndex == 4)
        let current = index == stepIndex
        return HStack(alignment: .firstTextBaseline, spacing: Theme.spacing) {
            Text("\(index)").font(Theme.numeric(.title3)).themeNumeric()
            VStack(alignment: .leading, spacing: Theme.spacing / 4) {
                Text(title).font(Theme.body(.headline))
                if current || done {
                    Text(detail)
                        .foregroundStyle(Theme.Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Label(done ? "Xong" : current ? "Đang làm" : "Chưa",
                  systemImage: done ? "checkmark.circle" : current ? "arrow.right.circle" : "circle")
                .symbolVariant(Theme.symbolVariant)
                .themeSectionHeader()
        }
        .padding(.vertical, Theme.spacing / 2)
        .themeHairline()
        .accessibilityElement(children: .combine)
    }

    private var measuring: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let elapsed = session.elapsed()
            HStack(spacing: Theme.spacing / 2) {
                ProgressView(value: elapsed, total: CalibrationFlow.measureSec)
                    .tint(Theme.Palette.accent)
                Text("\(elapsed.formatted(.number.precision(.fractionLength(1)))) trên "
                     + "\(CalibrationFlow.measureSec.formatted(.number.precision(.fractionLength(1)))) s")
                    .font(Theme.numeric())
                    .themeNumeric()
            }
        }
    }

    // MARK: - Nút ở đáy

    @ViewBuilder private var action: some View {
        switch session.flow.step {
        case .ventilate:
            Button("Tôi đã ra nơi thoáng") { withAnimation(Theme.animation) { session.confirmVentilated() } }
                .buttonStyle(PrimaryButtonStyle())
        case .warmupCheck:
            Button(session.message == nil ? "Bắt đầu đo" : "Thử lại") { Task { await session.run() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(session.blocker != nil)
        case .running:
            Label("Đang đo, chờ thiết bị báo kết quả…", systemImage: "hourglass")
                .symbolVariant(Theme.symbolVariant)
                .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
        case .result(.success):
            Button("Đo lại") { withAnimation(Theme.animation) { session.retry() } }
                .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.secondaryText))
        case .result:
            Button("Thử lại") { withAnimation(Theme.animation) { session.retry() } }
                .buttonStyle(PrimaryButtonStyle())
        }
    }
}
