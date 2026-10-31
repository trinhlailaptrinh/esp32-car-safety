import SwiftUI

struct ContentView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @State private var showSettings = false
    /// Giữ tới khi Cài đặt đóng hẳn: màn báo động không trình bày được từ view đang bị sheet che.
    @State private var settingsOnScreen = false
    @State private var confirmCalibrate = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if monitor.isSimulated { SimulationBadge() }
                    ConnectionBar()
                    if let s = monitor.status {
                        StatusBanner(status: s)
                        readings(s)
                        controls(s)
                    } else if monitor.connection == .needsFirmwareUpdate {
                        FirmwareUpdateHelp()
                    } else if !monitor.isSimulated {
                        NotConnectedHelp()
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Xe An Toàn")
            .toolbar {
                Button {
                    settingsOnScreen = true
                    showSettings = true
                } label: { Image(systemName: "gearshape") }
            }
            .sheet(isPresented: $showSettings, onDismiss: { settingsOnScreen = false }) {
                SettingsView().modifier(AlarmCover(allowed: true))
            }
            .alert("Lỗi", isPresented: Binding(get: { monitor.errorMessage != nil },
                                               set: { if !$0 { monitor.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(monitor.errorMessage ?? "") }
        }
        .modifier(AlarmCover(allowed: !settingsOnScreen))
    }

    private func readings(_ s: DeviceStatus) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            Tile(title: "CO (ước lượng)", icon: "aqi.medium",
                 value: !s.gasOn ? "TẮT" : s.gasFault ? "LỖI" : s.gasValid ? "\(s.coPpm) ppm" : "—",
                 tint: s.gasOn && s.coPpm >= 50 ? .red : .primary)
            Tile(title: "Khí cháy (ước lượng)", icon: "flame",
                 value: !s.gasOn ? "TẮT" : s.gasFault ? "LỖI" : s.gasValid ? "\(s.flammablePpm) ppm" : "—",
                 tint: s.gasOn && s.flammablePpm >= 1000 ? .red : .primary)
            Tile(title: "Người trên xe", icon: "figure.seated.side",
                 value: !s.radarOn ? "TẮT" : s.radarSilent ? "LỖI" : s.present ? "CÓ" : "Không",
                 tint: s.radarOn && s.present ? .orange : .primary)
            Tile(title: "Khoảng cách", icon: "ruler",
                 value: s.radarOn && s.distanceCm >= 0 ? String(format: "%.2f m", Double(s.distanceCm) / 100) : "—")
        }
    }

    private func controls(_ s: DeviceStatus) -> some View {
        VStack(spacing: 12) {
            Card {
                Toggle(isOn: Binding(get: { s.parked }, set: { monitor.send(.setParked($0)) })) {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Chế độ đỗ xe")
                            Text(s.parked ? (s.graceSec > 0 ? "Chờ \(s.graceSec) s để mọi người xuống xe" : "Đang canh người bị bỏ quên")
                                          : "Đang lái – chỉ giám sát khí độc")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "parkingsign.circle.fill").foregroundStyle(.yellow) }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cảm biến").font(.headline)
                    Toggle(isOn: Binding(get: { s.gasOn }, set: { monitor.send(.setGasSensor($0)) })) {
                        Label("Cảm biến khí độc (MQ9)", systemImage: "aqi.high")
                    }
                    Divider()
                    Toggle(isOn: Binding(get: { s.radarOn }, set: { monitor.send(.setRadar($0)) })) {
                        Label("Radar phát hiện người", systemImage: "dot.radiowaves.left.and.right")
                    }
                    if let warning = s.sensorWarning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            .disabled(monitor.busy)

            if s.alarm != .none {
                Button { monitor.acknowledge() } label: {
                    Label(s.alarm.acknowledgeTitle, systemImage: "speaker.slash.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).tint(.red)
            }

            Button { confirmCalibrate = true } label: {
                Label(s.calibrating ? "Đang hiệu chuẩn…" : "Hiệu chuẩn MQ9", systemImage: "tuningfork")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
            .disabled(monitor.busy || !s.gasValid || s.calibrating)
            .confirmationDialog("Chỉ hiệu chuẩn khi ở ngoài trời, không khí sạch.",
                                isPresented: $confirmCalibrate, titleVisibility: .visible) {
                Button("Hiệu chuẩn") { monitor.send(.calibrate) }
            }

            Text(String(format: "Radar: %@ · MQ9: %.2f V · Rs/R0 %.2f",
                        s.radarSilent ? "không có dữ liệu" : "có dữ liệu", s.volt, s.ratio))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Thành phần giao diện

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }
}

struct Tile: View {
    let title: String
    let icon: String
    let value: String
    var tint: Color = .primary

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title2.bold()).foregroundStyle(tint)
                    .contentTransition(.numericText())
            }
        }
    }
}

struct ConnectionBar: View {
    @Environment(VehicleMonitor.self) private var monitor

    var body: some View {
        HStack(spacing: 8) {
            switch monitor.connection {
            case .connected:
                Circle().fill(.green).frame(width: 8, height: 8)
                Text("Đã kết nối")
            case .connecting:
                ProgressView().controlSize(.mini)
                Text("Đang kết nối…")
            case .signalLost:
                Circle().fill(.red).frame(width: 8, height: 8)
                Text("Mất tín hiệu từ xe. Số đang hiện có thể đã cũ.")
            case .disconnected(let msg):
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(msg)
            case .needsFirmwareUpdate:
                Circle().fill(.red).frame(width: 8, height: 8)
                Text("Cần cập nhật firmware")
            }
            Spacer()
        }
        .font(.footnote).foregroundStyle(.secondary)
    }
}

/// Nhãn luôn hiện trên màn chính để không nhầm số mô phỏng với dữ liệu thật.
struct SimulationBadge: View {
    var body: some View {
        Label("Đang mô phỏng", systemImage: "play.rectangle")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
            .background(Theme.Palette.accent, in: .rect(cornerRadius: Theme.radius))
            .accessibilityIdentifier("simulation-badge")
    }
}

struct StatusBanner: View {
    let status: DeviceStatus

    var body: some View {
        let (bg, fg, icon): (Color, Color, String) = switch status.alarm {
        case .none: (.green.opacity(0.18), .green, "checkmark.shield.fill")
        case .gasWarn: (.orange.opacity(0.2), .orange, "exclamationmark.triangle.fill")
        default: (.red.opacity(0.2), .red, "light.beacon.max.fill")
        }
        VStack(spacing: 6) {
            Label(status.warmupSec > 0 && status.gasOn ? "Đang làm nóng cảm biến (\(status.warmupSec) s)" : status.alarm.title,
                  systemImage: status.warmupSec > 0 && status.alarm == .none ? "hourglass" : icon)
                .font(.title3.bold())
            if status.alarm != .none {
                Text(status.alarm.advice).font(.subheadline).multilineTextAlignment(.center)
            }
            if status.silenced { Text("(đã tắt tiếng)").font(.caption) }
        }
        .foregroundStyle(fg)
        .padding()
        .frame(maxWidth: .infinity)
        .background(bg, in: .rect(cornerRadius: 16))
    }
}

struct NotConnectedHelp: View {
    @Environment(VehicleMonitor.self) private var monitor

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Chưa kết nối với xe", systemImage: "antenna.radiowaves.left.and.right.slash").font(.headline)
                Text("Chưa có bộ thiết bị nào được nối. Bản Mô phỏng cho bạn xem thử các tình huống báo động mà không cần mạch.")
                if monitor.canRetryConnection {
                    Button("Thử nối lại") { monitor.retryConnection() }
                        .buttonStyle(.borderedProminent)
                }
                Button("Dùng bản Mô phỏng") { monitor.useSimulation() }
                    .buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
    }
}

struct FirmwareUpdateHelp: View {
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Cần cập nhật firmware", systemImage: "arrow.down.circle").font(.headline)
                Text("Bộ thiết bị đang dùng phiên bản khác với app nên app không đọc số đo của nó. Hãy nạp lại firmware mới nhất cho mạch.")
            }
            .font(.subheadline)
        }
    }
}

/// Trình bày màn báo động từ view đang ở trên cùng, để nó chiếm được màn hình cả khi Cài đặt đang mở.
private struct AlarmCover: ViewModifier {
    @Environment(VehicleMonitor.self) private var monitor
    let allowed: Bool

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: .constant(allowed && monitor.showsAlarmScreen)) {
            if let s = monitor.status { AlarmScreen(status: s) }
        }
    }
}

/// Màn hình báo động toàn màn hình, tài xế phải bấm xác nhận.
struct AlarmScreen: View {
    @Environment(VehicleMonitor.self) private var monitor
    let status: DeviceStatus
    @State private var pulse = false

    private var isPerson: Bool { status.alarm == .person || status.alarm == .critical }

    var body: some View {
        ZStack {
            (status.alarm == .gasWarn ? Color.orange : Color.red)
                .opacity(pulse ? 1 : 0.75)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.5).repeatForever(), value: pulse)
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: isPerson ? "figure.child.and.lock" : "aqi.high")
                    .font(.system(size: 96))
                Text(status.alarm.title).font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text(status.alarm.advice).font(.title3).multilineTextAlignment(.center)
                if let notice = monitor.linkLostNotice {
                    Label(notice, systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(.headline)
                        .accessibilityIdentifier("alarm-link-lost")
                }
                if status.gasOn && status.gasValid && status.alarm != .person {
                    Text("Ước lượng: CO \(status.coPpm) ppm · Khí cháy \(status.flammablePpm) ppm")
                        .font(.headline.monospacedDigit())
                }
                Spacer()
                Button { monitor.acknowledge() } label: {
                    Text(status.alarm.acknowledgeTitle)
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.red)
                Button("Gọi cấp cứu 115") {
                    if let url = URL(string: "tel://115") { UIApplication.shared.open(url) }
                }
                .font(.headline)
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .onAppear { pulse = true }
    }
}

struct SettingsView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var m = monitor
        NavigationStack {
            Form {
                if let current = monitor.scenario {
                    Section {
                        Picker("Kịch bản", selection: Binding(get: { current }, set: { monitor.runScenario($0) })) {
                            ForEach(SimulatedScenario.allCases) { Text($0.title).tag($0) }
                        }
                    } header: { Text("Mô phỏng") }
                }
                Section {
                    Toggle("Đọc cảnh báo bằng giọng nói", isOn: $m.voiceEnabled)
                } footer: {
                    Text("Ứng dụng giữ màn hình luôn sáng để không bỏ lỡ cảnh báo. Hãy đặt điện thoại trên giá đỡ và cắm sạc.")
                }
            }
            .navigationTitle("Cài đặt")
            .toolbar { Button("Xong") { dismiss() } }
        }
    }
}
