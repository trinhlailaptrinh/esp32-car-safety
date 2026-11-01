import SwiftUI
import UIKit

/// Giữ màn báo động trong một `UIWindow` riêng trên mức hộp thoại, nên nó đè lên mọi thứ app đang mở.
/// `fullScreenCover` ở view gốc không hiện được khi view gốc đang mở sheet hay hộp thoại.
/// Quan sát trực tiếp `VehicleMonitor` để không phụ thuộc SwiftUI vẽ lại view gốc đang bị che.
@MainActor
final class AlarmWindowController {
    static let level = UIWindow.Level.alert + 1

    private weak var scene: UIWindowScene?
    private weak var previousKey: UIWindow?
    private let monitor: VehicleMonitor
    private let contacts: EmergencyContacts
    private var window: UIWindow?
    private var stopped = false

    init(scene: UIWindowScene, monitor: VehicleMonitor, contacts: EmergencyContacts) {
        self.scene = scene
        self.monitor = monitor
        self.contacts = contacts
        track()
    }

    func stop() {
        stopped = true
        apply(shown: false)
    }

    private func track() {
        guard !stopped else { return }
        let shown = withObservationTracking {
            monitor.showsAlarmScreen && monitor.status != nil
        } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        apply(shown: shown)
    }

    private func apply(shown: Bool) {
        if shown { show() } else { hide() }
    }

    private func show() {
        guard window == nil, let scene else { return }
        previousKey = scene.keyWindow
        let root = UIHostingController(rootView: AlarmWindowRoot().environment(monitor).environment(contacts))
        root.view.accessibilityViewIsModal = true
        let new = UIWindow(windowScene: scene)
        new.windowLevel = Self.level
        new.rootViewController = root
        new.makeKeyAndVisible()
        window = new
    }

    private func hide() {
        guard let old = window else { return }
        old.isHidden = true
        old.rootViewController = nil
        window = nil
        // Trả lại quyền nhận chạm cho sheet hay màn đang mở bên dưới
        previousKey?.makeKey()
    }
}

/// Đọc `status` mới nhất để số đo trên màn báo động luôn chạy.
private struct AlarmWindowRoot: View {
    @Environment(VehicleMonitor.self) private var monitor

    var body: some View {
        if let status = monitor.status { AlarmScreen(status: status) }
    }
}

/// Đặt vào view gốc để biết cửa sổ thuộc scene nào; rời cửa sổ thì dừng theo dõi.
struct AlarmWindowAnchor: UIViewRepresentable {
    let monitor: VehicleMonitor
    let contacts: EmergencyContacts

    func makeUIView(context: Context) -> AnchorView {
        AnchorView(monitor: monitor, contacts: contacts)
    }

    func updateUIView(_ view: AnchorView, context: Context) {}

    final class AnchorView: UIView {
        private let monitor: VehicleMonitor
        private let contacts: EmergencyContacts
        private var controller: AlarmWindowController?

        init(monitor: VehicleMonitor, contacts: EmergencyContacts) {
            self.monitor = monitor
            self.contacts = contacts
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            controller?.stop()
            controller = window?.windowScene.map {
                AlarmWindowController(scene: $0, monitor: monitor, contacts: contacts)
            }
        }
    }
}
