import Foundation
import UIKit
import UserNotifications

nonisolated enum PermissionState: Equatable, Sendable {
    case notAsked, granted, denied
    /// Máy không có Bluetooth, ví dụ Simulator: hỏi quyền cũng vô ích.
    case unavailable

    /// Chữ và biểu tượng, không chỉ dựa vào màu.
    var label: (text: String, symbol: String) {
        switch self {
        case .notAsked: ("Chưa hỏi", "questionmark.circle")
        case .granted: ("Đã cho phép", "checkmark.circle")
        case .denied: ("Bị từ chối", "xmark.circle")
        case .unavailable: ("Máy này không có", "minus.circle")
        }
    }
}

/// Phần hỏi quyền của hệ thống, thay được trong test.
protocol OnboardingPermissions: AnyObject {
    func bluetoothState() -> PermissionState
    func notificationState() async -> PermissionState
    func requestBluetooth() async -> PermissionState
    func requestNotifications() async -> PermissionState
    /// iOS chỉ hỏi quyền một lần, bị từ chối thì chỉ đổi được trong Cài đặt.
    func openSettings()
}

final class SystemPermissions: OnboardingPermissions {
    private let bluetooth = BluetoothPermission()
    private var center: UNUserNotificationCenter { .current() }

    func bluetoothState() -> PermissionState { BluetoothPermission.current }
    func requestBluetooth() async -> PermissionState { await bluetooth.request() }

    func notificationState() async -> PermissionState {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .granted
        }
    }

    func requestNotifications() async -> PermissionState {
        // Lỗi của hệ thống coi như chưa cho phép: bước này không được chặn người dùng
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        return granted ? .granted : .denied
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
