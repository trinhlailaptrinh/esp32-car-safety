import SwiftUI
import UserNotifications

@main
struct XeAnToanApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var monitor: VehicleMonitor
    @State private var contacts: EmergencyContacts
    @State private var onboarding: OnboardingFlow
    @State private var relativeSettings: RelativeAlertSettings

    init() {
        let defaults = UserDefaults.standard
        let info = ProcessInfo.processInfo
        let link = DeviceLinkFactory.make(simulationChosen: defaults.bool(forKey: DeviceLinkFactory.simulationChosenKey))
        let history = HistoryStore.live()
        let parking = ParkingLocator(
            source: CoreLocationSource(), store: ParkingLocationStore(defaults: defaults),
            isEnabled: { defaults.bool(forKey: ParkingLocator.enabledKey) })
        let contacts = EmergencyContacts(defaults: defaults)
        let args = info.arguments, env = info.environment
        let relativeAlerts = RelativeAlertCoordinator.live(
            defaults: defaults, contacts: contacts, parking: parking, history: history,
            notifications: SystemNotifications(),
            timeScale: DeviceLinkFactory.timeScale(arguments: args, environment: env))
        if DeviceLinkFactory.wantsUITestReset(arguments: args, environment: env) {
            MockRelativeSeed.resetForUITests(defaults: defaults, contacts: contacts, credentials: BotCredentialsStore())
        }
        if DeviceLinkFactory.wantsMockRelative(arguments: args, environment: env) {
            MockRelativeSeed.apply(contacts: contacts, credentials: BotCredentialsStore())
        }
        let monitor = VehicleMonitor(link: link, history: history, parking: parking, relativeAlerts: relativeAlerts)
        _monitor = State(initialValue: monitor)
        _contacts = State(initialValue: contacts)
        let simulated = link.isSimulated
            || DeviceLinkFactory.wantsSimulation(arguments: info.arguments, environment: info.environment)
        _relativeSettings = State(initialValue: RelativeAlertSettings(
            defaults: defaults,
            makeNotifier: { platform, token in
                simulated ? MockRelativeNotifier(platform: platform)
                    : RelativeAlertSettings.liveNotifier(platform, token: token)
            },
            requestLocation: { if !simulated { parking.requestPermission() } }))
        _onboarding = State(initialValue: OnboardingFlow(
            monitor: monitor, contacts: contacts, permissions: SystemPermissions(), defaults: defaults,
            skip: DeviceLinkFactory.wantsSimulation(arguments: info.arguments, environment: info.environment)))
        AppDelegate.monitor = monitor
    }

    var body: some Scene {
        WindowGroup {
            AppRootView(onboarding: onboarding)
                .environment(monitor)
                .environment(contacts)
                .environment(relativeSettings)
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
