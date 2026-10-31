import UserNotifications
import XCTest
@testable import App

@MainActor
private final class FakeSiren: SirenPlaying {
    private(set) var loops: [Data] = []
    private(set) var stops = 0

    func startLoop(wav: Data) { loops.append(wav) }
    func stop() { stops += 1 }
}

@MainActor
private final class FakeVoice: VoiceSpeaking {
    private(set) var spoken: [String] = []
    private(set) var stops = 0

    func speak(_ text: String) { spoken.append(text) }
    func stop() { stops += 1 }
}

@MainActor
final class AlertPlayerTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("điều kiện không đạt", file: file, line: line)
    }

    /// Mỗi nhịp chờ xong ngay nhưng nhường lượt, đủ để test quan sát vòng lặp nhắc lại.
    private static let instant: AlertPlayer.Sleeper = { _ in await Task.yield() }
    /// Chờ tới khi bị huỷ, vòng lặp dừng ở nhịp đầu.
    private static let forever: AlertPlayer.Sleeper = { _ in try await Task.sleep(for: .seconds(3600)) }

    func testPlayLoopsSirenVibratesAndSpeaksVietnamese() async {
        let siren = FakeSiren(), voice = FakeVoice()
        var vibrations = 0
        let player = AlertPlayer(siren: siren, voice: voice, vibrate: { vibrations += 1 }, sleep: Self.forever)

        player.play(.person)
        await waitUntil { vibrations == 1 }

        XCTAssertEqual(siren.loops, [SirenSound.loopWav(AlarmType.person.beepPattern)])
        XCTAssertEqual(voice.spoken, [AlarmType.person.speech])
        player.stop()
    }

    func testRemindsAgainUntilStopped() async {
        let voice = FakeVoice()
        var vibrations = 0
        let player = AlertPlayer(siren: FakeSiren(), voice: voice, vibrate: { vibrations += 1 }, sleep: Self.instant)

        player.play(.gasDanger)
        await waitUntil { vibrations >= 3 }
        player.stop()

        let count = vibrations
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(vibrations, count, "đã dừng thì không rung nữa")
    }

    func testVoiceOffStillVibrates() async {
        let voice = FakeVoice()
        var vibrations = 0
        let player = AlertPlayer(siren: FakeSiren(), voice: voice, vibrate: { vibrations += 1 }, sleep: Self.forever)
        player.voiceEnabled = false

        player.play(.person)
        await waitUntil { vibrations == 1 }

        XCTAssertTrue(voice.spoken.isEmpty)
        player.stop()
    }

    func testTurningVoiceOffCutsSpeechAtOnce() {
        let voice = FakeVoice()
        let player = AlertPlayer(siren: FakeSiren(), voice: voice, vibrate: {}, sleep: Self.forever)
        player.voiceEnabled = false
        XCTAssertEqual(voice.stops, 1)
    }

    func testStopSilencesEverything() {
        let siren = FakeSiren(), voice = FakeVoice()
        let player = AlertPlayer(siren: siren, voice: voice, vibrate: {}, sleep: Self.forever)
        player.play(.critical)
        let before = (siren.stops, voice.stops)
        player.stop()
        XCTAssertEqual(siren.stops, before.0 + 1)
        XCTAssertEqual(voice.stops, before.1 + 1)
    }

    // MARK: - Tiếng còi

    private func wavSeconds(_ data: Data) -> Double {
        let rate = data[24..<28].reversed().reduce(0) { $0 << 8 | Int($1) }
        return Double(data.count - 44) / Double(rate * 2)
    }

    func testLoopWavIsOneCycleOfThePattern() throws {
        let data = try XCTUnwrap(SirenSound.loopWav(AlarmType.person.beepPattern))
        XCTAssertEqual(String(decoding: data[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
        XCTAssertEqual(wavSeconds(data), 1, accuracy: 0.01)
    }

    func testNoneHasNoSiren() {
        XCTAssertNil(SirenSound.loopWav(AlarmType.none.beepPattern))
        XCTAssertNil(SirenSound.wav(AlarmType.none.beepPattern, seconds: 25))
    }

    func testNotificationSoundIsWavUnder30SecondsInLibrarySounds() throws {
        let library = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: library) }

        let file = try SirenSound.installIfNeeded(library: library)

        XCTAssertEqual(file.deletingLastPathComponent().lastPathComponent, "Sounds")
        XCTAssertEqual(file.lastPathComponent, SirenSound.fileName)
        let seconds = wavSeconds(try Data(contentsOf: file))
        XCTAssertLessThan(seconds, 30)
        XCTAssertGreaterThan(seconds, 20)
    }

    func testInstallKeepsExistingFile() throws {
        let library = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: library) }
        let file = try SirenSound.installIfNeeded(library: library)
        try Data([1]).write(to: file)

        try SirenSound.installIfNeeded(library: library)

        XCTAssertEqual(try Data(contentsOf: file), Data([1]))
    }

    func testInstallFailureThrows() throws {
        let blocked = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: blocked) }
        try Data([1]).write(to: blocked)  // tệp nằm đúng chỗ thư mục Library
        XCTAssertThrowsError(try SirenSound.installIfNeeded(library: blocked))
    }

    func testAlarmNotificationUsesInstalledSirenInForegroundListOnly() {
        let request = SystemNotifications.request(for: .alarm(.person))
        XCTAssertEqual(request.content.sound, UNNotificationSound(named: UNNotificationSoundName(SirenSound.fileName)))
        XCTAssertNotEqual(request.content.sound, .default)
        XCTAssertNil(request.trigger, "báo động gửi ngay")
        XCTAssertFalse(AlertNotification.showsBanner(id: AlertNotification.alarmId))
        XCTAssertTrue(AlertNotification.showsBanner(id: AlertNotification.leftVehicleId))
    }
}
