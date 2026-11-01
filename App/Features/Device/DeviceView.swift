import SwiftUI

struct DeviceView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @State private var confirmCalibrate = false

    var body: some View {
        @Bindable var m = monitor
        NavigationStack {
            Form {
                if let current = monitor.scenario {
                    Section("Mô phỏng") {
                        Picker("Kịch bản", selection: Binding(get: { current }, set: { monitor.runScenario($0) })) {
                            ForEach(SimulatedScenario.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                if let s = monitor.status {
                    Section("Cảm biến") {
                        Toggle("Hai cảm biến khí", isOn: Binding(get: { s.gasOn }, set: { monitor.send(.setGasSensor($0)) }))
                        Toggle("Radar", isOn: Binding(get: { s.radarOn }, set: { monitor.send(.setRadar($0)) }))
                        if let warning = s.sensorWarning {
                            Label(warning, systemImage: "exclamationmark.triangle")
                        }
                        Button(s.calibrating ? "Đang hiệu chuẩn…" : "Hiệu chuẩn") { confirmCalibrate = true }
                            .disabled(monitor.busy || !s.gasValid || s.calibrating)
                            .confirmationDialog("Chỉ hiệu chuẩn khi ở ngoài trời, không khí sạch.",
                                                isPresented: $confirmCalibrate, titleVisibility: .visible) {
                                Button("Hiệu chuẩn") { monitor.send(.calibrate) }
                            }
                    }
                    .disabled(monitor.busy)
                } else {
                    Section("Nối thiết bị") {
                        Text("1. Cấp nguồn cho mạch trên xe")
                        Text("2. Bật Bluetooth trên iPhone")
                        Text("3. Để iPhone gần mạch")
                        if monitor.canRetryConnection { Button("Thử nối lại") { monitor.retryConnection() } }
                        if !monitor.isSimulated { Button("Dùng bản Mô phỏng") { monitor.useSimulation() } }
                    }
                }
                Section {
                    NavigationLink("Người thân") { ContactsView() }
                }
                Section {
                    Toggle("Đọc cảnh báo bằng giọng nói", isOn: $m.voiceEnabled)
                } footer: {
                    Text("Ứng dụng giữ màn hình luôn sáng để không bỏ lỡ cảnh báo. Hãy đặt điện thoại trên giá đỡ và cắm sạc.")
                }
            }
            .font(Theme.body())
            .navigationTitle("Thiết bị")
        }
    }
}
