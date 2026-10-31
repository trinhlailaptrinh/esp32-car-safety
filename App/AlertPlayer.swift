import AVFoundation
import UIKit
import UserNotifications

/// Phát cảnh báo cho tài xế: còi, rung, giọng nói tiếng Việt và thông báo hệ thống.
@MainActor
final class AlertPlayer: NSObject {
    private var player: AVAudioPlayer?
    private var playing: AlarmType = .none
    private let speech = AVSpeechSynthesizer()
    private var repeatTask: Task<Void, Never>?

    var voiceEnabled = true

    override init() {
        super.init()
        // .playback: vẫn kêu khi gạt công tắc im lặng
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.duckOthers])
    }

    static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Cập nhật âm thanh theo mức báo động hiện tại. `silenced` = tài xế đã tắt tiếng.
    func update(alarm: AlarmType, silenced: Bool) {
        let target: AlarmType = silenced ? .none : alarm
        guard target != playing else { return }
        playing = target
        stopSound()
        guard target != .none else { return }

        try? AVAudioSession.sharedInstance().setActive(true)
        if let data = Self.beepWav(target.beepPattern) {
            player = try? AVAudioPlayer(data: data)
            player?.numberOfLoops = -1
            player?.volume = 1
            player?.play()
        }
        // Rung và nhắc lại bằng giọng nói cho tới khi hết báo động
        repeatTask = Task { [weak self] in
            while !Task.isCancelled {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                self?.speak(target)
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    func notify(_ alarm: AlarmType) {
        let content = UNMutableNotificationContent()
        content.title = "🚨 " + alarm.title
        content.body = alarm.advice
        content.sound = .defaultCritical
        content.interruptionLevel = .timeSensitive
        let req = UNNotificationRequest(identifier: "alarm", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    func notifyDisconnected() {
        let content = UNMutableNotificationContent()
        content.title = "Mất kết nối với xe"
        content.body = "Không nhận được dữ liệu từ xe. Hãy lại gần xe và kiểm tra nguồn của mạch."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "conn", content: content, trigger: nil))
    }

    func stopAll() {
        playing = .none
        stopSound()
    }

    private func stopSound() {
        repeatTask?.cancel()
        repeatTask = nil
        player?.stop()
        player = nil
        speech.stopSpeaking(at: .immediate)
    }

    private func speak(_ alarm: AlarmType) {
        guard voiceEnabled, !alarm.speech.isEmpty else { return }
        let u = AVSpeechUtterance(string: alarm.speech)
        u.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        u.rate = 0.48
        speech.speak(u)
    }

    /// Tạo một chu kỳ tiếng bíp 2700 Hz (giống còi trên mạch) dạng WAV để phát lặp lại.
    private static func beepWav(_ p: (on: Double, off: Double)) -> Data? {
        let rate = 22050.0
        let onN = Int(p.on * rate), offN = Int(p.off * rate)
        guard onN > 0 else { return nil }
        var samples = [Int16](repeating: 0, count: onN + offN)
        let fade = min(200, onN / 4)
        for i in 0..<onN {
            var amp = 0.8
            if i < fade { amp *= Double(i) / Double(fade) }
            if i > onN - fade { amp *= Double(onN - i) / Double(fade) }
            samples[i] = Int16(amp * sin(2 * .pi * 2700 * Double(i) / rate) * Double(Int16.max))
        }

        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataSize = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36) + dataSize)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(dataSize)
        samples.forEach { put($0) }
        return d
    }
}
