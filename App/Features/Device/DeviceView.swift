import SwiftUI

struct DeviceView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @State private var settings: DeviceSettings?
    @State private var confirmForget = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    connectionHeader
                    if let error = monitor.errorMessage {
                        errorBox(error)
                    }
                    if let s = monitor.status, let settings {
                        sensors(s, settings)
                        options(s, settings)
                    } else if monitor.connection != .connecting {
                        connectSteps
                    }
                    simulation
                    voice
                    if !monitor.isSimulated, monitor.status != nil { forget }
                }
                .padding(Theme.spacing)
                .disabled(monitor.busy)
            }
            .background(Theme.Palette.background)
            .font(Theme.body())
            .foregroundStyle(Theme.Palette.text)
            .navigationTitle("Thiết bị")
            .safeAreaInset(edge: .bottom) { bottomActions }
            .confirmationDialog(settings?.confirmationTitle ?? "",
                                isPresented: Binding(get: { settings?.pendingOff != nil },
                                                     set: { if !$0 { settings?.cancelOff() } }),
                                titleVisibility: .visible) {
                Button("Tắt", role: .destructive) { settings?.confirmOff() }
                Button("Huỷ", role: .cancel) { settings?.cancelOff() }
            } message: {
                Text(settings?.confirmationMessage ?? "")
            }
            .confirmationDialog("Quên thiết bị này?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Quên thiết bị", role: .destructive) { settings?.forgetDevice() }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Ứng dụng sẽ ngắt kết nối và không tự nối lại thiết bị này nữa.")
            }
        }
        .task { if settings == nil { settings = DeviceSettings(monitor: monitor) } }
    }

    // MARK: - Kết nối

    private var connectionText: (String, String) {
        switch monitor.connection {
        case .connecting: ("Đang tìm và nối thiết bị…", "antenna.radiowaves.left.and.right")
        case .connected: (monitor.isSimulated ? "Đã nối bản Mô phỏng" : "Đã nối", "checkmark.circle")
        case .signalLost: ("Mất tín hiệu, số đang hiện có thể đã cũ", "wifi.exclamationmark")
        case .disconnected(let why): (why, "bolt.horizontal.circle")
        case .needsFirmwareUpdate: ("Mạch dùng giao thức khác, cần cập nhật phần mềm mạch", "exclamationmark.triangle")
        }
    }

    private var connectionHeader: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("Kết nối").themeSectionHeader()
            HStack(spacing: Theme.spacing / 2) {
                if monitor.connection == .connecting {
                    ProgressView()
                } else {
                    Image(systemName: connectionText.1).symbolVariant(Theme.symbolVariant)
                }
                Text(connectionText.0).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if let s = monitor.status {
                HStack {
                    Text("Phiên bản giao thức").foregroundStyle(Theme.Palette.secondaryText)
                    Spacer()
                    Text("\(s.version)").themeNumeric()
                }
            }
            if monitor.canRetryConnection {
                Button("Nối thiết bị") { monitor.connectDevice() }
                    .frame(minHeight: Theme.minTapSize)
            }
        }
    }

    private func errorBox(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Label(text, systemImage: "exclamationmark.triangle").symbolVariant(Theme.symbolVariant)
            Button("Đóng thông báo") { monitor.errorMessage = nil }
                .frame(minHeight: Theme.minTapSize)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard()
    }

    private var connectSteps: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("Nối thiết bị").themeSectionHeader()
            Text("1. Cấp nguồn cho mạch")
            Text("2. Bật Bluetooth trên iPhone")
            Text("3. Để iPhone gần mạch")
        }
    }

    // MARK: - Cảm biến

    private func sensors(_ s: DeviceStatus, _ settings: DeviceSettings) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Cảm biến").themeSectionHeader()
            sensorRow(.gas, title: "Cảm biến khí (CO và khí cháy)", s, settings)
            sensorRow(.radar, title: "Radar phát hiện người", s, settings)
            Text("Tắt cảm biến chỉ có hiệu lực tới lần khởi động lại; sau đó thiết bị tự bật lại.")
                .font(Theme.body(.footnote))
                .foregroundStyle(Theme.Palette.secondaryText)
                .padding(.top, Theme.spacing / 2)
        }
    }

    private func sensorRow(_ sensor: DeviceSensor, title: String, _ s: DeviceStatus,
                           _ settings: DeviceSettings) -> some View {
        let condition = sensor.condition(s)
        return Toggle(isOn: Binding(get: { sensor.isOn(s) }, set: { settings.setSensor(sensor, on: $0) })) {
            VStack(alignment: .leading, spacing: Theme.spacing / 4) {
                Text(title)
                Label(condition.text, systemImage: condition.symbol)
                    .symbolVariant(Theme.symbolVariant)
                    .font(Theme.body(.footnote))
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
        }
        .tint(Theme.Palette.accent)
        .frame(minHeight: Theme.minTapSize)
        .padding(.vertical, Theme.spacing / 2)
        .themeHairline()
    }

    // MARK: - Tuỳ chọn

    private func options(_ s: DeviceStatus, _ settings: DeviceSettings) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("Nơi lắp").themeSectionHeader()
            Picker("Nơi lắp", selection: Binding(get: { s.placeHome }, set: { settings.setPlace(home: $0) })) {
                Text("Xe").tag(false)
                Text("Nhà").tag(true)
            }
            .pickerStyle(.segmented)
            if !s.placeHome {
                Toggle("Tự đỗ xe", isOn: Binding(get: { s.autoParkOn }, set: { settings.setAutoPark($0) }))
                    .tint(Theme.Palette.accent)
                    .frame(minHeight: Theme.minTapSize)
                    .themeHairline()
            }
            NavigationLink { ContactsView() } label: {
                HStack {
                    Label("Người thân", systemImage: "person.2").symbolVariant(Theme.symbolVariant)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.Palette.secondaryText)
                }
                .frame(minHeight: Theme.minTapSize)
            }
            .themeHairline()
        }
    }

    private var simulation: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text("Mô phỏng").themeSectionHeader()
            if let current = monitor.scenario {
                Picker("Kịch bản", selection: Binding(get: { current }, set: { monitor.runScenario($0) })) {
                    ForEach(SimulatedScenario.allCases) { Text($0.title).tag($0) }
                }
                .frame(minHeight: Theme.minTapSize)
                .accessibilityIdentifier("scenario-picker")
                Button("Chuyển sang thiết bị thật") { monitor.connectDevice() }
                    .frame(minHeight: Theme.minTapSize)
            } else {
                Text("Thử các tình huống mà không cần mạch.")
                    .foregroundStyle(Theme.Palette.secondaryText)
                Button("Chuyển sang mô phỏng") { monitor.useSimulation() }
                    .frame(minHeight: Theme.minTapSize)
            }
        }
    }

    private var voice: some View {
        @Bindable var m = monitor
        return VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Toggle("Đọc cảnh báo bằng giọng nói", isOn: $m.voiceEnabled)
                .tint(Theme.Palette.accent)
                .frame(minHeight: Theme.minTapSize)
            Text("Ứng dụng giữ màn hình luôn sáng để không bỏ lỡ cảnh báo. Hãy đặt điện thoại trên giá đỡ và cắm sạc.")
                .font(Theme.body(.footnote))
                .foregroundStyle(Theme.Palette.secondaryText)
        }
    }

    private var forget: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Button(role: .destructive) { confirmForget = true } label: {
                Label("Quên thiết bị", systemImage: "xmark.circle").symbolVariant(Theme.symbolVariant)
            }
            .frame(minHeight: Theme.minTapSize)
            Text("Để xoá hẳn ghép đôi, vào Cài đặt > Bluetooth, chọn thiết bị, bấm Quên thiết bị này.")
                .font(Theme.body(.footnote))
                .foregroundStyle(Theme.Palette.secondaryText)
        }
    }

    // MARK: - Hành động ở đáy

    @ViewBuilder private var bottomActions: some View {
        if monitor.status != nil, monitor.connection == .connected {
            HStack(spacing: Theme.spacing) {
                NavigationLink {
                    CalibrationView(monitor: monitor)
                } label: {
                    Text("Hiệu chuẩn")
                        .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.secondaryText))
                }
                Button("Thử còi") { monitor.send(.testOutputs) }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .disabled(monitor.busy)
            .padding(Theme.spacing)
            .background(Theme.Palette.background)
        }
    }
}
