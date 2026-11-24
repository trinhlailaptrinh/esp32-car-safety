import UIKit

/// `beginBackgroundTask` thật: xin thêm thời gian nền để gửi xong khi app đang ở nền.
@MainActor
final class SystemBackgroundTasks: BackgroundTasking {
    private var tasks: [Int: UIBackgroundTaskIdentifier] = [:]
    private var next = 0

    func begin(expiration: @escaping @MainActor () -> Void) -> Int? {
        next += 1
        let key = next
        let id = UIApplication.shared.beginBackgroundTask(withName: "relative-alert") { [weak self] in
            Task { @MainActor in
                expiration()
                self?.end(key)
            }
        }
        guard id != .invalid else { return nil }
        tasks[key] = id
        return key
    }

    func end(_ id: Int) {
        guard let task = tasks.removeValue(forKey: id) else { return }
        UIApplication.shared.endBackgroundTask(task)
    }
}

extension RelativeAlertCoordinator {
    /// Bản chạy thật: bot qua Keychain, vị trí qua `ParkingLocator`, kết quả vào Lịch sử.
    static func live(defaults: UserDefaults, contacts: EmergencyContacts, parking: ParkingLocator,
                     history: HistoryStore, notifications: any NotificationScheduling,
                     timeScale: Double = 1) -> RelativeAlertCoordinator {
        let credentials = BotCredentialsStore()
        let scale = max(1, timeScale)
        return RelativeAlertCoordinator(
            isEnabled: { defaults.bool(forKey: ParkingLocator.enabledKey) },
            recipients: { RelativeRecipient.linked(contactIDs: contacts.contacts.map(\.id), credentials: credentials) },
            notifier: { platform in
                guard let token = credentials.token(platform) else { return nil }
                let transport = URLSessionBotTransport()
                return switch platform {
                case .telegram: TelegramBotClient(token: token, transport: transport)
                case .zalo: ZaloBotClient(token: token, transport: transport)
                }
            },
            resolveLocation: { await parking.resolve() },
            userName: { defaults.string(forKey: userNameKey) ?? "" },
            userPhone: { defaults.string(forKey: userPhoneKey) },
            notifications: notifications,
            background: SystemBackgroundTasks(),
            record: { outcome, time, simulated in history.record(outcome, at: time, simulated: simulated) },
            sleep: { try? await Task.sleep(for: $0 / scale) },
            countdownDelay: RelativeAlertCoordinator.delay / scale)
    }
}

extension HistoryStore {
    func record(_ outcome: RelativeAlertOutcome, at time: Date, simulated: Bool) {
        switch outcome {
        case .sent(let telegram, let zalo):
            addAppEvent(code: HistoryAppEvent.relativesAlerted, arg: telegram, value: zalo, at: time, simulated: simulated)
        case .simulated:
            addAppEvent(code: HistoryAppEvent.relativesSimulated, at: time, simulated: true)
        case .failed(let reason):
            addAppEvent(code: HistoryAppEvent.relativesFailed, arg: reason.rawValue, at: time, simulated: simulated)
        }
    }
}
