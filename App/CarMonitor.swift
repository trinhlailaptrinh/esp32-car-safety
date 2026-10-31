import Foundation
import Observation
import UIKit

/// Hỏi trạng thái ESP32 mỗi giây và phát cảnh báo khi có nguy hiểm.
@MainActor
@Observable
final class CarMonitor {
    enum Connection: Equatable { case connecting, online, offline(String) }

    private(set) var status: DeviceStatus?
    private(set) var connection: Connection = .connecting
    private(set) var lastUpdate: Date?
    var errorMessage: String?
    /// Một lệnh đang gửi tới ESP32, dùng để khóa nút tránh bấm liên tục.
    private(set) var busy = false

    var host: String {
        didSet { UserDefaults.standard.set(host, forKey: "host") }
    }
    var voiceEnabled: Bool {
        didSet { UserDefaults.standard.set(voiceEnabled, forKey: "voice"); alerts.voiceEnabled = voiceEnabled }
    }

    private let alerts = AlertPlayer()
    private var pollTask: Task<Void, Never>?
    private var lastAlarm: AlarmType = .none
    private var failCount = 0
    private var notifiedOffline = false

    init() {
        host = UserDefaults.standard.string(forKey: "host") ?? "192.168.4.1"
        voiceEnabled = UserDefaults.standard.object(forKey: "voice") as? Bool ?? true
        alerts.voiceEnabled = voiceEnabled
    }

    private var client: DeviceClient { DeviceClient(host: host) }

    func start() {
        guard pollTask == nil else { return }
        AlertPlayer.requestNotificationPermission()
        // Để màn hình luôn sáng khi điện thoại đặt trên giá đỡ trong xe
        UIApplication.shared.isIdleTimerDisabled = true
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func refreshNow() async { await poll() }

    private func poll() async {
        do {
            let s = try await client.status()
            failCount = 0
            notifiedOffline = false
            connection = .online
            lastUpdate = .now
            apply(s)
        } catch {
            failCount += 1
            if failCount >= 3 {
                connection = .offline("Không kết nối được \(host)")
                // Mất kết nối giữa chừng: không biết tình trạng trong xe nên phải báo tài xế
                if !notifiedOffline && status != nil {
                    notifiedOffline = true
                    alerts.notifyDisconnected()
                }
                alerts.stopAll()
                lastAlarm = .none
            }
        }
    }

    private func apply(_ s: DeviceStatus) {
        status = s
        if s.alarm > lastAlarm && !s.silenced {
            alerts.notify(s.alarm)
        }
        lastAlarm = s.alarm
        alerts.update(alarm: s.alarm, silenced: s.silenced)
    }

    // MARK: - Lệnh điều khiển

    func setParked(_ on: Bool) { send { try await $0.setParked(on) } }
    func setSensor(_ sensor: Sensor, on: Bool) { send { try await $0.setSensor(sensor, on: on) } }
    func calibrate() { send("Hiệu chuẩn thất bại. Chờ cảm biến làm nóng xong rồi thử lại.") { try await $0.calibrate() } }

    /// Tắt tiếng còi (khí độc) hoặc xác nhận đã kiểm tra xe (người bị bỏ quên).
    func acknowledge() {
        alerts.stopAll()
        send { try await $0.silence() }
    }

    private func send(_ failMessage: String = "Không gửi được lệnh tới xe.",
                      _ op: @escaping @Sendable (DeviceClient) async throws -> Void) {
        let c = client
        busy = true
        Task {
            do { try await op(c) } catch { errorMessage = failMessage }
            busy = false
            await poll()
        }
    }
}
