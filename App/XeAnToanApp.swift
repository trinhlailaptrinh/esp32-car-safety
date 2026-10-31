import SwiftUI
import UserNotifications

@main
struct XeAnToanApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var monitor = CarMonitor()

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

    // Hiện thông báo cả khi đang mở app
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
