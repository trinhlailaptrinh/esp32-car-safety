import AudioToolbox
import AVFoundation

/// Phần `AlertCoordinator` điều khiển.
protocol AlarmSounding: AnyObject {
    var voiceEnabled: Bool { get set }
    func play(_ alarm: AlarmType)
    func stop()
}

/// Bọc AVAudioPlayer để test không phát tiếng thật.
protocol SirenPlaying: AnyObject {
    func startLoop(wav: Data)
    func stop()
}

/// Bọc AVSpeechSynthesizer.
protocol VoiceSpeaking: AnyObject {
    func speak(_ text: String)
    func stop()
}

/// Còi lặp, rung và giọng đọc tiếng Việt cho tới khi được dừng.
final class AlertPlayer: AlarmSounding {
    typealias Sleeper = @Sendable (Duration) async throws -> Void

    static let repeatInterval = Duration.seconds(8)

    var voiceEnabled = true {
        didSet { if !voiceEnabled { voice.stop() } }
    }

    private let siren: any SirenPlaying
    private let voice: any VoiceSpeaking
    private let vibrate: @MainActor () -> Void
    private let sleep: Sleeper
    private var repeatTask: Task<Void, Never>?

    init(siren: any SirenPlaying = AudioPlayerSiren(),
         voice: any VoiceSpeaking = VietnameseVoice(),
         vibrate: @escaping @MainActor () -> Void = { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) },
         sleep: @escaping Sleeper = { try await Task.sleep(for: $0) }) {
        self.siren = siren
        self.voice = voice
        self.vibrate = vibrate
        self.sleep = sleep
    }

    func play(_ alarm: AlarmType) {
        stop()
        guard alarm != .none else { return }
        if let wav = SirenSound.loopWav(alarm.beepPattern) { siren.startLoop(wav: wav) }
        repeatTask = Task { [weak self, sleep] in
            while !Task.isCancelled {
                self?.remind(alarm)
                do { try await sleep(Self.repeatInterval) } catch { return }
            }
        }
    }

    func stop() {
        repeatTask?.cancel()
        repeatTask = nil
        siren.stop()
        voice.stop()
    }

    private func remind(_ alarm: AlarmType) {
        vibrate()
        if voiceEnabled && !alarm.speech.isEmpty { voice.speak(alarm.speech) }
    }
}

final class AudioPlayerSiren: SirenPlaying {
    private var player: AVAudioPlayer?

    init() {
        // .playback: vẫn kêu khi gạt công tắc im lặng
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.duckOthers])
    }

    func startLoop(wav: Data) {
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: wav)
        player?.numberOfLoops = -1
        player?.volume = 1
        player?.play()
    }

    func stop() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

final class VietnameseVoice: VoiceSpeaking {
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        utterance.rate = 0.48
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
