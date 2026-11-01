@testable import App
import Foundation

@MainActor
final class FakeNotifications: NotificationScheduling {
    private(set) var permissionRequests = 0
    private(set) var scheduled: [AlertNotification] = []
    private(set) var cancelled: [String] = []

    func requestPermission() { permissionRequests += 1 }
    func schedule(_ notification: AlertNotification) { scheduled.append(notification) }
    func cancel(id: String) { cancelled.append(id) }
}

@MainActor
final class FakeSound: AlarmSounding {
    var voiceEnabled = true
    private(set) var played: [AlarmType] = []
    private(set) var playedAtHome: [Bool] = []
    private(set) var stops = 0
    private(set) var isPlaying = false

    func play(_ alarm: AlarmType, atHome: Bool) {
        played.append(alarm)
        playedAtHome.append(atHome)
        isPlaying = true
    }

    func stop() {
        stops += 1
        isPlaying = false
    }
}

extension DeviceStatus {
    /// Khung mẫu đặt ở xe, không báo động.
    static func sample(alarm: AlarmType = .none, silenced: Bool = false, present: Bool = false,
                       placeHome: Bool = false) -> DeviceStatus {
        DeviceStatus(version: ProtocolV1.version, seq: 0, alarm: alarm, gasLevel: .ok,
                     parked: true, silenced: silenced, gasValid: true, present: present,
                     gasOn: true, radarOn: true, gasFault: false, radarSilent: false,
                     placeHome: placeHome, autoParkOn: true, needsCalibration: false,
                     personAlarm: false, autoParked: false, calibrating: false,
                     coPpm: 0, flammablePpm: 0, distanceCm: -1, ratioX100: 0,
                     warmupSec: 0, graceSec: 0, voltMv: 0, uptimeSec: 0)
    }
}
