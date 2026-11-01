import XCTest
@testable import App

@MainActor
final class AlarmPlaybookTests: XCTestCase {
    private let levels: [AlarmType] = [.gasWarn, .person, .gasDanger, .critical]

    private func book(_ alarm: AlarmType, home: Bool) throws -> AlarmPlaybook {
        try XCTUnwrap(AlarmPlaybook.make(alarm, atHome: home))
    }

    private func allText(_ b: AlarmPlaybook) -> [String] {
        [b.title, b.summary, b.acknowledgeTitle, b.speech] + b.steps + [b.footnote].compactMap { $0 }
    }

    /// Tách theo từ để "xem" không bị tính là "xe".
    private func mentionsVehicle(_ text: String) -> Bool {
        text.lowercased().split { !$0.isLetter }.contains("xe")
    }

    private func gasStatus(_ alarm: AlarmType, home: Bool = false, co: UInt16, flammable: UInt16) -> DeviceStatus {
        var s = DeviceStatus.sample(alarm: alarm, placeHome: home)
        s.coPpm = co
        s.flammablePpm = flammable
        return s
    }

    // MARK: - Tiêu chí 1

    func testEveryLevelHasOwnGuidanceInBothPlaces() throws {
        for home in [false, true] {
            let books = try levels.map { try book($0, home: home) }
            XCTAssertEqual(Set(books.map(\.summary)).count, levels.count, "mỗi mức một câu riêng")
            for b in books {
                XCTAssertFalse(b.title.isEmpty)
                XCTAssertFalse(b.speech.isEmpty)
                XCTAssertGreaterThanOrEqual(b.steps.count, 2)
                XCTAssertTrue(b.steps.allSatisfy { !$0.isEmpty })
                XCTAssertFalse(b.symbol.isEmpty, "trạng thái không chỉ dựa vào màu")
            }
        }
    }

    func testCarAndHomeGuidanceDiffer() throws {
        for alarm in levels {
            XCTAssertNotEqual(try book(alarm, home: false).steps, try book(alarm, home: true).steps)
        }
    }

    func testHomeNeverMentionsVehicle() throws {
        for alarm in levels {
            for text in allText(try book(alarm, home: true)) {
                XCTAssertFalse(mentionsVehicle(text), "ở nhà vẫn nhắc xe: \(text)")
            }
        }
    }

    func testVehicleCheckCatchesVehicleWordButNotXem() {
        XCTAssertTrue(mentionsVehicle("Rời khỏi XE ngay."))
        XCTAssertFalse(mentionsVehicle("Hãy xem bếp gas."))
    }

    func testCarGuidanceTellsDriverAboutTheCar() throws {
        for alarm in levels {
            XCTAssertTrue(try allText(book(alarm, home: false)).contains(where: mentionsVehicle))
        }
    }

    func testNoAlarmHasNoPlaybook() {
        XCTAssertNil(AlarmPlaybook.make(.none, atHome: false))
        XCTAssertNil(AlarmPlaybook.make(.none, atHome: true))
    }

    func testAcknowledgeWordingFollowsWhatTheDeviceDoes() throws {
        XCTAssertEqual(try book(.person, home: false).acknowledgeTitle, "Đã kiểm tra xe")
        XCTAssertEqual(try book(.critical, home: false).acknowledgeTitle, "Đã kiểm tra xe")
        XCTAssertEqual(try book(.gasWarn, home: false).acknowledgeTitle, "Tắt tiếng 5 phút")
        XCTAssertEqual(try book(.gasDanger, home: false).acknowledgeTitle, "Tắt tiếng 5 phút")
        // Trong nhà không có báo "người": xác nhận mức nguy cấp chỉ tắt tiếng
        XCTAssertEqual(try book(.critical, home: true).acknowledgeTitle, "Tắt tiếng 5 phút")
        XCTAssertEqual(try book(.gasDanger, home: true).acknowledgeTitle, "Tắt tiếng 5 phút")
    }

    func testCriticalInCarWarnsThatButtonSilencesTheRemainingGas() throws {
        XCTAssertNotNil(try book(.critical, home: false).footnote)
        XCTAssertNil(try book(.critical, home: true).footnote)
    }

    // MARK: - Số đo

    func testGasSentenceLeadsWithEstimatedCo() throws {
        let sentence = try book(.gasDanger, home: false).sentence(for: gasStatus(.gasDanger, co: 240, flammable: 900))
        XCTAssertTrue(sentence.hasPrefix("CO ước lượng 240 ppm."), sentence)
    }

    func testPersonAlarmShowsNoGasReadout() throws {
        let b = try book(.person, home: false)
        let s = gasStatus(.person, co: 9, flammable: 64)
        XCTAssertNil(b.gasReadout(for: s))
        XCTAssertEqual(b.sentence(for: s), b.summary)
    }

    func testBrokenGasSensorShowsNoNumbers() throws {
        let b = try book(.critical, home: false)
        var s = gasStatus(.critical, co: 400, flammable: 2100)
        XCTAssertEqual(b.gasReadout(for: s)?.co, 400)
        XCTAssertEqual(b.gasReadout(for: s)?.flammable, 2100)

        s.gasOn = false
        XCTAssertNil(b.gasReadout(for: s))
        s.gasOn = true
        s.gasValid = false
        XCTAssertNil(b.gasReadout(for: s))
        XCTAssertEqual(b.sentence(for: s), b.summary)
    }

    // MARK: - Lệnh khi bấm xác nhận

    func testCriticalWithPersonAlarmNeedsTwoAcknowledgesToCloseTheScreen() {
        var s = DeviceStatus.sample(alarm: .critical)
        s.personAlarm = true
        XCTAssertEqual(AlarmPlaybook.acknowledgeCommands(for: s), [.acknowledge, .acknowledge])
    }

    func testPresenceNoteShowsRadarDistanceOnlyWhenItHasOne() throws {
        let person = try book(.person, home: false)
        var s = DeviceStatus.sample(alarm: .person, placeHome: false)
        s.radarOn = true
        s.radarSilent = false
        s.distanceCm = 85
        XCTAssertEqual(person.presenceNote(for: s), "Radar thấy có người, cách 85 cm")
        s.distanceCm = 120
        XCTAssertEqual(person.presenceNote(for: s), "Radar thấy có người, cách 1,2 m")
        s.distanceCm = -1
        XCTAssertEqual(person.presenceNote(for: s), "Radar thấy có người")
        s.radarSilent = true
        XCTAssertNil(person.presenceNote(for: s), "radar lỗi thì không nói có số đo")
    }

    func testOtherAlarmsNeedOneAcknowledge() {
        var person = DeviceStatus.sample(alarm: .person)
        person.personAlarm = true
        XCTAssertEqual(AlarmPlaybook.acknowledgeCommands(for: person), [.acknowledge])
        XCTAssertEqual(AlarmPlaybook.acknowledgeCommands(for: .sample(alarm: .gasDanger)), [.acknowledge])
        XCTAssertEqual(AlarmPlaybook.acknowledgeCommands(for: .sample(alarm: .critical, placeHome: true)), [.acknowledge])
        XCTAssertEqual(AlarmPlaybook.acknowledgeCommands(for: nil), [.acknowledge])
    }

    // MARK: - Nơi lắp đi tới còi và thông báo

    func testHomeAlarmSpeechAndNotificationDoNotMentionVehicle() throws {
        let sound = FakeSound()
        let notifications = FakeNotifications()
        let alerts = AlertCoordinator(sound: sound, notifications: notifications)

        alerts.update(.sample(alarm: .gasDanger, placeHome: true))

        XCTAssertEqual(sound.playedAtHome, [true])
        let n = try XCTUnwrap(notifications.scheduled.last)
        XCTAssertFalse(mentionsVehicle(n.title) || mentionsVehicle(n.body), n.body)
    }

    func testLinkLostNoticeFollowsPlace() throws {
        let alerts = AlertCoordinator(sound: FakeSound(), notifications: FakeNotifications())
        alerts.update(.sample(alarm: .gasDanger, placeHome: true))
        alerts.connectionChanged(to: .disconnected("Mất kết nối."))
        XCTAssertFalse(mentionsVehicle(try XCTUnwrap(alerts.linkLostNotice)))
    }

    func testPlayerSpeaksHomeSentenceAtHome() async throws {
        let voice = RecordingVoice()
        let player = AlertPlayer(siren: SilentSiren(), voice: voice, vibrate: {}, sleep: { _ in
            try await Task.sleep(for: .seconds(60))
        })
        player.play(.gasDanger, atHome: true)
        for _ in 0..<100 where voice.spoken.isEmpty { await Task.yield() }
        player.stop()
        XCTAssertEqual(voice.spoken, [try book(.gasDanger, home: true).speech])
    }
}

private final class RecordingVoice: VoiceSpeaking {
    private(set) var spoken: [String] = []
    func speak(_ text: String) { spoken.append(text) }
    func stop() {}
}

private final class SilentSiren: SirenPlaying {
    func startLoop(wav: Data) {}
    func stop() {}
}
