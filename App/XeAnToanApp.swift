import SwiftUI
import UserNotifications

@main
struct XeAnToanApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var monitor = VehicleMonitor()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(monitor)
                .onAppear { monitor.start() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Hiện thông báo cả khi đang mở app, trừ báo động: màn báo động và còi trong app đã lo
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        AlertNotification.showsBanner(id: notification.request.identifier) ? [.banner, .sound, .list] : [.list]
    }
}
