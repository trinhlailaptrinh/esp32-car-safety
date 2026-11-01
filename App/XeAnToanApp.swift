import SwiftUI
import UserNotifications

@main
struct XeAnToanApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var monitor: VehicleMonitor
    @State private var contacts = EmergencyContacts(defaults: .standard)

    init() {
        let monitor = VehicleMonitor(history: .live())
        _monitor = State(initialValue: monitor)
        AppDelegate.monitor = monitor
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(monitor)
                .environment(contacts)
                .onAppear { monitor.start() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// App đặt trước khi iOS gọi `didFinishLaunching`.
    static var monitor: VehicleMonitor?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // iOS đánh thức app để khôi phục Bluetooth: không có màn hình nên `onAppear` không chạy,
        // mà phải tạo lại CBCentralManager ngay trong lúc khởi động này
        if launchOptions?[.bluetoothCentrals] != nil { Self.monitor?.start() }
        return true
    }

    // Hiện thông báo cả khi đang mở app, trừ báo động: màn báo động và còi trong app đã lo
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        AlertNotification.showsBanner(id: notification.request.identifier) ? [.banner, .sound, .list] : [.list]
    }
}
