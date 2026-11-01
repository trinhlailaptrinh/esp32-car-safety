import SwiftUI

/// Bắt đầu lần đầu (mục 17). Bước, chữ và nút đều đọc từ `OnboardingFlow`.
struct OnboardingView: View {
    let flow: OnboardingFlow
    @Environment(VehicleMonitor.self) private var monitor
    @Environment(EmergencyContacts.self) private var contacts
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            header
            if flow.step == .contacts {
                OnboardingStepStrip(current: flow.step, isProblem: false)
                    .padding(.horizontal, Theme.spacing)
                ContactsView()
            } else {
                content
            }
            actions
        }
        .font(Theme.body())
        .foregroundStyle(Theme.Palette.text)
        .background(Theme.Palette.background.ignoresSafeArea())
        .background(AlarmWindowAnchor(monitor: monitor, contacts: contacts))
        .animation(Theme.animation, value: flow.step)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await flow.refreshPermissions() } }
        }
        .task(id: flow.step) {
            guard flow.step == .device else { return }
            while !Task.isCancelled {
                flow.tick(now: .now)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var header: some View {
        HStack {
            if flow.canGoBack {
                Button { flow.back() } label: {
                    Label("Quay lại", systemImage: "chevron.left").symbolVariant(Theme.symbolVariant)
                }
                .font(Theme.body(.headline))
                .frame(minHeight: Theme.minTapSize)
            }
            Spacer()
            Text("Bước \(flow.step.number)/\(OnboardingStep.allCases.count)")
                .font(Theme.numeric(.subheadline).weight(.semibold))
                .textCase(.uppercase)
                .frame(minHeight: Theme.minTapSize)
        }
        .tint(Theme.Palette.text)
        .padding(.horizontal, Theme.spacing)
    }

    private var content: some View {
        let screen = flow.screen
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                OnboardingDial(screen: screen, progress: flow.step == .device ? flow.searchProgress : 0)
                    .frame(maxWidth: .infinity)
                OnboardingStepStrip(current: flow.step, isProblem: screen.isProblem)
                titleBlock(screen)
                if flow.step == .permissions { permissionRows }
                if flow.step == .place { placePicker }
                if let note = screen.note {
                    Label(note, systemImage: flow.step == .place ? "exclamationmark.triangle" : "dot.radiowaves.left.and.right")
                        .symbolVariant(Theme.symbolVariant)
                        .font(Theme.body(.subheadline))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("onboarding-note")
                }
            }
            .padding(.horizontal, Theme.spacing)
            .padding(.bottom, Theme.spacing)
        }
    }

    private func titleBlock(_ screen: OnboardingScreen) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.spacing / 2) {
                if screen.isProblem { Image(systemName: "exclamationmark.triangle").symbolVariant(Theme.symbolVariant) }
                Text(screen.title)
            }
            .font(Theme.title(.title))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("onboarding-title")
            Text(screen.message)
                .foregroundStyle(Theme.Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var permissionRows: some View {
        VStack(spacing: 0) {
            permissionRow("Bluetooth", reason: "Nhận số đo từ thiết bị, kể cả khi khoá màn hình.", state: flow.bluetooth)
            permissionRow("Thông báo", reason: "Báo động và nhắc kiểm tra xe khi app không mở.", state: flow.notifications)
            if flow.notifications == .denied, flow.bluetooth != .denied {
                HStack {
                    Text("Không có thông báo thì app không báo được khi ở nền.")
                        .font(Theme.body(.footnote))
                        .foregroundStyle(Theme.Palette.secondaryText)
                    Spacer(minLength: Theme.spacing)
                    Button(OnboardingAction.openSettings.title) { run(.openSettings) }
                        .font(Theme.body(.subheadline))
                        .tint(Theme.Palette.text)
                        .frame(minHeight: Theme.minTapSize)
                }
                .padding(.top, Theme.spacing / 2)
            }
        }
    }

    private func permissionRow(_ name: String, reason: String, state: PermissionState) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 4) {
            HStack {
                Text(name).font(Theme.title(.headline))
                Spacer(minLength: Theme.spacing)
                Label(state.label.text, systemImage: state.label.symbol)
                    .symbolVariant(Theme.symbolVariant)
                    .font(Theme.body(.footnote))
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
            Text(reason)
                .font(Theme.body(.subheadline))
                .foregroundStyle(Theme.Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Theme.spacing / 2)
        .themeHairline()
        .accessibilityElement(children: .combine)
    }

    private var placePicker: some View {
        HStack(spacing: Theme.spacing) {
            placeChoice("Xe", symbol: "car", home: false)
            placeChoice("Nhà", symbol: "house", home: true)
        }
        .disabled(flow.isBusy)
    }

    private func placeChoice(_ title: String, symbol: String, home: Bool) -> some View {
        let selected = flow.placeHome == home
        return Button { flow.choosePlace(home: home) } label: {
            Label(title, systemImage: selected ? "checkmark" : symbol)
                .symbolVariant(Theme.symbolVariant)
                .font(Theme.body(.headline))
                .foregroundStyle(selected ? Theme.Palette.onAccent : Theme.Palette.text)
                .frame(maxWidth: .infinity, minHeight: Theme.minTapSize * 1.3)
                .background(selected ? Theme.Palette.accent : Theme.Palette.surface, in: .rect(cornerRadius: Theme.radius))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actions: some View {
        HStack(spacing: Theme.spacing) {
            if let secondary = flow.secondaryAction { secondaryButton(secondary) }
            if flow.step == .device, flow.devicePhase == .searching {
                HStack(spacing: Theme.spacing / 2) {
                    ProgressView().tint(Theme.Palette.text)
                    Text("Đang dò").font(Theme.body(.headline))
                }
                .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                .accessibilityElement(children: .combine)
            } else if let primary = flow.primaryAction {
                Button { run(primary) } label: {
                    Label { Text(primary.title) } icon: { Image(systemName: "arrow.right") }
                        .labelStyle(TrailingIconLabelStyle())
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("onboarding-primary")
            }
        }
        .disabled(flow.isBusy)
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, Theme.spacing / 2)
    }

    private func secondaryButton(_ action: OnboardingAction) -> some View {
        Button { run(action) } label: {
            Text(action.title)
                .font(Theme.body(.headline))
                .foregroundStyle(Theme.Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                .padding(.horizontal, Theme.spacing / 2)
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.text, lineWidth: 2))
        }
        .accessibilityIdentifier("onboarding-secondary")
    }

    private func run(_ action: OnboardingAction) {
        Task { await flow.perform(action) }
    }
}

/// Chữ bên trái, mũi tên bên phải như bản vẽ.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.title
            Spacer(minLength: Theme.spacing / 2)
            configuration.icon
        }
    }
}
