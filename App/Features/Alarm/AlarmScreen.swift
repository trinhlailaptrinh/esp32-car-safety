import SwiftUI

/// Màn báo động chiếm cả màn hình: chuyện gì đang xảy ra, số đo, làm gì tiếp theo, gọi ai.
struct AlarmScreen: View {
    @Environment(VehicleMonitor.self) private var monitor
    @Environment(EmergencyContacts.self) private var contacts
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var callError: String?
    let status: DeviceStatus

    private var book: AlarmPlaybook? { status.playbook }
    /// Hổ phách cho mức cảnh báo, đỏ cho các mức còn lại; luôn kèm chữ và biểu tượng.
    private var tone: Color { status.alarm == .gasWarn ? .orange : .red }
    private var ink: Color { status.alarm == .gasWarn ? .black : .white }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacing * 1.5) {
                voiceRow
                dial
                guidance
                notices
                calls
            }
            .padding(Theme.spacing)
        }
        .safeAreaInset(edge: .bottom) { acknowledgeArea }
        .foregroundStyle(ink)
        .background(tone.ignoresSafeArea())
        // Không có dòng này thì id trên view gốc đè mất id của nút con (alarm-acknowledge) trong XCUITest
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("alarm-screen")
    }

    private var voiceRow: some View {
        @Bindable var m = monitor
        return Toggle(isOn: $m.voiceEnabled) {
            Label("Giọng đọc", systemImage: "speaker.wave.2").font(Theme.body(.subheadline))
        }
        .tint(.black)
        .frame(minHeight: Theme.minTapSize)
    }

    private var dial: some View {
        let readout = book?.gasReadout(for: status)
        return ZStack {
            DialTicks(count: 41, from: .degrees(150), to: .degrees(390), length: Theme.spacing)
                .stroke(ink, lineWidth: 2)
            VStack(spacing: Theme.spacing / 2) {
                Label(book?.title ?? status.alarm.title, systemImage: book?.symbol ?? "exclamationmark.triangle")
                    .font(Theme.title(.headline))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                if let readout {
                    Text("\(readout.co)")
                        .font(Theme.numeric(.largeTitle))
                        .lineLimit(1)
                        .scaleEffect(2)
                        .padding(.vertical, Theme.spacing * 1.5)
                    Text("ppm CO ước lượng").font(Theme.body(.subheadline))
                    Text("Khí cháy \(readout.flammable) ppm ước lượng").font(Theme.numeric(.caption))
                } else {
                    Image(systemName: book?.symbol ?? "exclamationmark.triangle")
                        .symbolVariant(Theme.symbolVariant)
                        .font(Theme.title(.largeTitle))
                    Text(book?.presenceNote(for: status) ?? "Chưa đọc được số đo khí")
                        .font(Theme.body(.subheadline))
                        .multilineTextAlignment(.center)
                }
                if monitor.isSimulated { simulationLabel }
            }
            .padding(Theme.spacing * 2.5)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: Theme.minTapSize * 7)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenLabel(book: book, status: status))
        .accessibilityIdentifier("alarm-dial")
    }

    /// Câu VoiceOver đọc cho mặt báo động: mức báo động rồi số đo ước lượng.
    static func spokenLabel(book: AlarmPlaybook?, status: DeviceStatus) -> String {
        let title = book?.title ?? status.alarm.title
        if let readout = book?.gasReadout(for: status) {
            return "Báo động: \(title). CO ước lượng \(readout.co) ppm, khí cháy ước lượng \(readout.flammable) ppm"
        }
        let note = book?.presenceNote(for: status) ?? "Chưa đọc được số đo khí"
        return "Báo động: \(title). \(note)"
    }

    private var simulationLabel: some View {
        Label("Đang mô phỏng", systemImage: "play.rectangle")
            .font(Theme.body(.caption))
            .textCase(.uppercase)
            .padding(.horizontal, Theme.spacing / 2)
            .padding(.vertical, Theme.spacing / 4)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius / 2).stroke(ink))
            .accessibilityIdentifier("alarm-simulation-badge")
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            Text(book?.summary ?? status.alarm.advice).font(Theme.title(.title3))
            ForEach(Array((book?.steps ?? []).enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: Theme.spacing) {
                    Text("\(index + 1)").font(Theme.numeric(.headline))
                    Text(step).font(Theme.body())
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var notices: some View {
        if let relativeAlerts = monitor.relativeAlerts {
            RelativeCountdownView(coordinator: relativeAlerts, ink: ink)
        }
        if let notice = monitor.linkLostNotice {
            Label(notice, systemImage: "antenna.radiowaves.left.and.right.slash")
                .font(Theme.body(.headline))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("alarm-link-lost")
        }
        // Hộp thoại lỗi của view gốc nằm dưới cửa sổ này nên phải nói ngay tại đây
        if let error = callError ?? monitor.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle")
                .font(Theme.body(.subheadline))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("alarm-error")
        }
    }

    private var calls: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.spacing))
            : AnyLayout(HStackLayout(spacing: Theme.spacing))
        return VStack(spacing: Theme.spacing) {
            layout {
                emergencyCall("115 Cấp cứu", url: PhoneDialer.ambulance, number: "115")
                emergencyCall("114 Cứu hoả", url: PhoneDialer.fire, number: "114")
            }
            ForEach(contacts.contacts) { contact in
                Button { call(contact.telURL, fallback: contact.phone) } label: {
                    Label("Gọi \(contact.name)", systemImage: "phone")
                        .font(Theme.body(.headline))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                        .padding(.horizontal, Theme.spacing)
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(ink))
                }
                .foregroundStyle(ink)
            }
        }
    }

    private func emergencyCall(_ title: String, url: URL?, number: String) -> some View {
        Button { call(url, fallback: number) } label: {
            Label(title, systemImage: "phone")
                .font(Theme.title(.headline))
                .foregroundStyle(tone == .orange ? Color.white : Color.red)
                .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                .padding(.horizontal, Theme.spacing / 2)
                .background(ink, in: .rect(cornerRadius: Theme.radius))
        }
    }

    private func call(_ url: URL?, fallback: String) {
        let failure = "Không mở được cuộc gọi. Hãy tự bấm số \(fallback) trên điện thoại."
        guard let url else {
            callError = failure
            return
        }
        callError = nil
        openURL(url) { accepted in
            if !accepted { callError = failure }
        }
    }

    private var acknowledgeArea: some View {
        VStack(spacing: Theme.spacing / 2) {
            if let footnote = book?.footnote {
                Text(footnote)
                    .font(Theme.body(.caption))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { monitor.acknowledge() } label: {
                Text(book?.acknowledgeTitle ?? status.alarm.acknowledgeTitle)
                    .font(Theme.title(.title2))
                    .foregroundStyle(tone == .orange ? Color.white : Color.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTapSize * 1.5)
                    .background(ink, in: .rect(cornerRadius: Theme.radius))
            }
            .accessibilityIdentifier("alarm-acknowledge")
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.bottom, Theme.spacing / 2)
        .background(tone)
    }
}
