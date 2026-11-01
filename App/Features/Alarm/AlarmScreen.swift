import SwiftUI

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
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: isPerson ? "figure.child.and.lock" : "aqi.high")
                        .font(Theme.title(.largeTitle)).imageScale(.large)
                    Text(status.alarm.title).font(Theme.title(.largeTitle))
                    Text(status.alarm.advice).font(Theme.body(.title3))
                    if let notice = monitor.linkLostNotice {
                        Label(notice, systemImage: "antenna.radiowaves.left.and.right.slash")
                            .font(Theme.body(.headline))
                            .accessibilityIdentifier("alarm-link-lost")
                    }
                    if status.gasOn && status.gasValid && status.alarm != .person {
                        Text("Ước lượng: CO \(status.coPpm) ppm · Khí cháy \(status.flammablePpm) ppm")
                            .font(Theme.numeric(.headline))
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Button { monitor.acknowledge() } label: {
                        Text(status.alarm.acknowledgeTitle).font(Theme.title(.title2))
                            .frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.red)
                    Button("Gọi cấp cứu 115") {
                        if let url = URL(string: "tel://115") { UIApplication.shared.open(url) }
                    }
                    .font(Theme.body(.headline))
                }
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .accessibilityIdentifier("alarm-screen")
        .onAppear { pulse = true }
    }
}
