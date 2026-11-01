import SwiftUI

/// Khung bốn tab; màn báo động nằm ở cửa sổ riêng phía trên, xem `AlarmWindowController`.
struct RootTabView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @Environment(EmergencyContacts.self) private var contacts

    var body: some View {
        TabView {
            MonitorView().tabItem { Label("Giám sát", systemImage: "gauge.with.dots.needle.33percent") }
            HistoryView().tabItem { Label("Lịch sử", systemImage: "clock.arrow.circlepath") }
            PrincipleView().tabItem { Label("Nguyên lý", systemImage: "book") }
            DeviceView().tabItem { Label("Thiết bị", systemImage: "cpu") }
        }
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
