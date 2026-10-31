import SwiftUI

struct ContentView: View {
    @Environment(CarMonitor.self) private var monitor
    @State private var showSettings = false
    @State private var confirmCalibrate = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ConnectionBar()
                    if let s = monitor.status {
                        StatusBanner(status: s)
                        readings(s)
                        controls(s)
                    } else {
                        NotConnectedHelp()
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Xe An Toàn")
            .refreshable { await monitor.refreshNow() }
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .alert("Lỗi", isPresented: Binding(get: { monitor.errorMessage != nil },
                                               set: { if !$0 { monitor.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(monitor.errorMessage ?? "") }
        }
        .fullScreenCover(isPresented: Binding(
            get: { (monitor.status.map { $0.alarm != .none && !$0.silenced }) ?? false },
            set: { _ in })) {
            if let s = monitor.status { AlarmScreen(status: s) }
        }
    }

    private func readings(_ s: DeviceStatus) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            Tile(title: "CO", icon: "aqi.medium",
                 value: !s.gasOn ? "TẮT" : s.valid ? "\(Int(s.co)) ppm" : "—",
                 tint: s.gasOn && s.co >= 50 ? .red : .primary)
            Tile(title: "Khí cháy LPG/CH4", icon: "flame",
                 value: !s.gasOn ? "TẮT" : s.valid ? "\(Int(s.flammable)) ppm" : "—",
                 tint: s.gasOn && s.flammable >= 1000 ? .red : .primary)
            Tile(title: "Người trên xe", icon: "figure.seated.side",
                 value: !s.radarOn ? "TẮT" : s.present ? "CÓ" : "Không",
                 tint: s.radarOn && s.present ? .orange : .primary)
            Tile(title: "Khoảng cách", icon: "ruler",
                 value: s.radarOn && s.dist >= 0 ? String(format: "%.2f m", Double(s.dist) / 100) : "—")
        }
    }

    private func controls(_ s: DeviceStatus) -> some View {
        VStack(spacing: 12) {
            Card {
                Toggle(isOn: Binding(get: { s.parked }, set: { monitor.setParked($0) })) {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Chế độ đỗ xe")
                            Text(s.parked ? (s.grace > 0 ? "Chờ \(s.grace) s để mọi người xuống xe" : "Đang canh người bị bỏ quên")
                                          : "Đang lái – chỉ giám sát khí độc")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "parkingsign.circle.fill").foregroundStyle(.yellow) }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cảm biến").font(.headline)
                    Toggle(isOn: Binding(get: { s.gasOn }, set: { monitor.setSensor(.gas, on: $0) })) {
                        Label("Cảm biến khí độc (MQ9)", systemImage: "aqi.high")
                    }
                    Divider()
                    Toggle(isOn: Binding(get: { s.radarOn }, set: { monitor.setSensor(.radar, on: $0) })) {
                        Label("Radar phát hiện người", systemImage: "dot.radiowaves.left.and.right")
                    }
                    if !s.gasOn || !s.radarOn {
                        Label("Cảm biến đang tắt sẽ không báo động. Nhớ bật lại khi dùng xe.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            .disabled(monitor.busy)

            if s.alarm != .none {
                Button { monitor.acknowledge() } label: {
                    Label(s.alarm == .person || s.alarm == .critical ? "Đã kiểm tra xe" : "Tắt tiếng còi 5 phút",
                          systemImage: "speaker.slash.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).tint(.red)
            }

            Button { confirmCalibrate = true } label: {
                Label("Hiệu chuẩn MQ9", systemImage: "tuningfork").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
            .disabled(monitor.busy || !s.gasOn || s.warmup > 0)
            .confirmationDialog("Chỉ hiệu chuẩn khi ở ngoài trời, không khí sạch.",
                                isPresented: $confirmCalibrate, titleVisibility: .visible) {
                Button("Hiệu chuẩn") { monitor.calibrate() }
            }

            Text(String(format: "Radar UART: %@ · MQ9: %.2f V · Rs/R0 %.2f · R0 %.1fk",
                        s.radarUart ? "có dữ liệu" : "không có dữ liệu", s.volt, s.ratio, s.r0))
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
    @Environment(CarMonitor.self) private var monitor

    var body: some View {
        HStack(spacing: 8) {
            switch monitor.connection {
            case .online:
                Circle().fill(.green).frame(width: 8, height: 8)
                Text("Đã kết nối \(monitor.host)")
            case .connecting:
                ProgressView().controlSize(.mini)
                Text("Đang kết nối…")
            case .offline(let msg):
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(msg)
            }
            Spacer()
        }
        .font(.footnote).foregroundStyle(.secondary)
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
            Label(status.warmup > 0 && status.gasOn ? "Đang làm nóng cảm biến (\(status.warmup) s)" : status.alarm.title,
                  systemImage: status.warmup > 0 && status.alarm == .none ? "hourglass" : icon)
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
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Chưa kết nối với xe", systemImage: "wifi.exclamationmark").font(.headline)
                Text("1. Mở Cài đặt → Wi‑Fi, chọn **XeAnToan-ESP32** (mật khẩu 12345678).")
                Text("2. Nếu iOS báo \"Không có kết nối Internet\", chọn giữ kết nối.")
                Text("3. Quay lại ứng dụng, cho phép quyền **Mạng cục bộ** khi được hỏi.")
                Button("Mở Cài đặt") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
    }
}

/// Màn hình báo động toàn màn hình, tài xế phải bấm xác nhận.
struct AlarmScreen: View {
    @Environment(CarMonitor.self) private var monitor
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
                if status.gasOn && status.valid && status.alarm != .person {
                    Text("CO \(Int(status.co)) ppm · Khí cháy \(Int(status.flammable)) ppm")
                        .font(.headline.monospacedDigit())
                }
                Spacer()
                Button { monitor.acknowledge() } label: {
                    Text(isPerson ? "ĐÃ KIỂM TRA XE" : "TẮT TIẾNG 5 PHÚT")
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
    @Environment(CarMonitor.self) private var monitor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var m = monitor
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.4.1", text: $m.host)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Địa chỉ ESP32") } footer: {
                    Text("Mặc định 192.168.4.1 khi kết nối WiFi XeAnToan-ESP32.")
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
