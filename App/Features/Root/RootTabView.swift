import SwiftUI

/// Khung bốn tab; màn báo động nằm ở cửa sổ riêng phía trên, xem `AlarmWindowController`.
struct RootTabView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @Environment(EmergencyContacts.self) private var contacts

    @State private var tab = Tab.monitor

    private enum Tab: Hashable { case monitor, history, principle, device }

    var body: some View {
        TabView(selection: $tab) {
            MonitorView().tabItem { Label("Giám sát", systemImage: "gauge.with.dots.needle.33percent") }
                .tag(Tab.monitor)
            HistoryView().tabItem { Label("Lịch sử", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)
            PrincipleView().tabItem { Label("Nguyên lý", systemImage: "book") }
                .tag(Tab.principle)
            DeviceView().tabItem { Label("Thiết bị", systemImage: "cpu") }
                .tag(Tab.device)
        }
        // Bấm xác nhận trên màn báo động thì về Giám sát để thấy trạng thái sau đó (đã tắt tiếng...).
        .onChange(of: monitor.acknowledgeCount) { tab = .monitor }
        .tint(Theme.Palette.accent)
        .background(AlarmWindowAnchor(monitor: monitor, contacts: contacts))
        .alert("Lỗi", isPresented: Binding(get: { monitor.errorMessage != nil },
                                           set: { if !$0 { monitor.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(monitor.errorMessage ?? "") }
    }
}

/// Nhãn luôn hiện để không nhầm số mô phỏng với dữ liệu thật.
struct SimulationBadge: View {
    var body: some View {
        Label("Đang mô phỏng", systemImage: "play.rectangle")
            .font(Theme.body(.subheadline))
            .foregroundStyle(Theme.Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
            .background(Theme.Palette.accent, in: .rect(cornerRadius: Theme.radius))
            .accessibilityIdentifier("simulation-badge")
    }
}
