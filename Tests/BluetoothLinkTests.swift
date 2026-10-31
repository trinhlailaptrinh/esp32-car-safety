import XCTest
@testable import App

@MainActor
private final class FakePeripheral: BLEPeripheral {
    let identifier: UUID
    var state: BLEPeripheralState
    var prepareCount = 0
    var subscribeCount = 0
    var logReads = 0
    var written: [Data] = []

    init(identifier: UUID = UUID(), state: BLEPeripheralState = .disconnected) {
        self.identifier = identifier
        self.state = state
    }

    func prepare() { prepareCount += 1 }
    func subscribeStatus() { subscribeCount += 1 }
    func readLog() { logReads += 1 }
    func writeCommand(_ payload: Data) { written.append(payload) }
}

@MainActor
private final class FakeCentral: BLECentral {
    var onEvent: ((BLEEvent) -> Void)?
    var state = BLEAdapterState.unknown
    var activateCount = 0
    var scanCount = 0
    var stopScanCount = 0
    var knownToSystem: [UUID: FakePeripheral] = [:]
    var connects: [UUID] = []
    var cancels: [UUID] = []

    func activate() { activateCount += 1 }
    func scan() { scanCount += 1 }
    func stopScan() { stopScanCount += 1 }
    func retrievePeripheral(_ id: UUID) -> (any BLEPeripheral)? { knownToSystem[id] }
    func connect(_ peripheral: any BLEPeripheral) { connects.append(peripheral.identifier) }
    func cancel(_ peripheral: any BLEPeripheral) { cancels.append(peripheral.identifier) }

    func power(_ new: BLEAdapterState) {
        state = new
        onEvent?(.stateChanged(new))
    }

    func emit(_ event: BLEEvent) { onEvent?(event) }
}

@MainActor
final class BluetoothLinkTests: XCTestCase {
    private let suiteName = "BluetoothLinkTests-\(UUID().uuidString)"
    private var clock = ContinuousClock.now
    private let central = FakeCentral()

    private func makeDefaults() throws -> UserDefaults {
        let name = suiteName
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    private func makeLink(central: FakeCentral? = nil) throws -> BluetoothLink {
        BluetoothLink(central: central ?? self.central, defaults: try makeDefaults(),
                      now: { [unowned self] in clock }, sleeper: nil)
    }

    private func elapse(_ seconds: Double, _ link: BluetoothLink) {
        clock = clock.advanced(by: .seconds(seconds))
        link.tick()
    }

    /// Khung thật lấy từ tệp mẫu đối chiếu: đang lái, không khí sạch.
    private func frame(version: UInt8 = 1, seq: UInt8 = 1) -> Data {
        let hex = "0101000034020c005700ffff000200000000e00208070000"
        var bytes = stride(from: 0, to: hex.count, by: 2).map { offset -> UInt8 in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16) ?? 0
        }
        bytes[0] = version
        bytes[1] = seq
        return Data(bytes)
    }

    private let logFrame = Data([1, 1, 0x34, 0x12, 5, 0, 0, 0, 7, 0, 0, 0])

    /// Đưa link tới lúc đã bật notify, chưa có khung nào.
    private func subscribe(_ link: BluetoothLink, _ p: FakePeripheral) {
        central.emit(.connected(p))
        central.emit(.prepared(p, ok: true))
        central.emit(.subscribed(p, ok: true))
    }

    private func connected(_ link: BluetoothLink) -> FakePeripheral {
        let p = FakePeripheral()
        link.start()
        central.power(.poweredOn)
        central.emit(.discovered(p))
        subscribe(link, p)
        central.emit(.statusFrame(p, frame()))
        return p
    }

    private func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }

    // MARK: - Dò, nối, nhận khung

    func testScansByServiceThenConnectsAndReceivesFrames() async throws {
        let link = try makeLink()
        let p = FakePeripheral()
        link.start()
        XCTAssertEqual(link.connection, .connecting)
        XCTAssertEqual(central.scanCount, 0, "chưa sẵn sàng thì không được ra lệnh cho Bluetooth")

        central.power(.poweredOn)
        XCTAssertEqual(central.scanCount, 1)

        central.emit(.discovered(p))
        XCTAssertEqual(central.stopScanCount, 1)
        XCTAssertEqual(central.connects, [p.identifier])

        central.emit(.connected(p))
        XCTAssertEqual(p.prepareCount, 1)
        central.emit(.prepared(p, ok: true))
        XCTAssertEqual(p.subscribeCount, 1)
        central.emit(.subscribed(p, ok: true))
        XCTAssertEqual(link.connection, .connecting, "chưa có khung nào thì chưa coi là nối xong")

        var updates = link.statusUpdates().makeAsyncIterator()
        central.emit(.statusFrame(p, frame(seq: 9)))
        XCTAssertEqual(link.connection, .connected)
        XCTAssertEqual(link.latestStatus?.seq, 9)
        let streamed = await updates.next()
        XCTAssertEqual(streamed?.seq, 9)
    }

    func testSecondDiscoveryDuringConnectIsIgnored() throws {
        let link = try makeLink()
        link.start()
        central.power(.poweredOn)
        let first = FakePeripheral()
        central.emit(.discovered(first))
        central.emit(.discovered(FakePeripheral()))
        XCTAssertEqual(central.connects, [first.identifier])
    }

    func testRemembersPairedDeviceAndReconnectsWithoutScanning() throws {
        let first = try makeLink()
        let p = connected(first)
        first.stop()

        let nextCentral = FakeCentral()
        nextCentral.knownToSystem[p.identifier] = p
        let next = try makeLink(central: nextCentral)
        next.start()
        nextCentral.power(.poweredOn)
        XCTAssertEqual(nextCentral.connects, [p.identifier])
        XCTAssertEqual(nextCentral.scanCount, 0)
    }

    func testDeviceIsNotRememberedBeforePairingSucceeds() throws {
        let link = try makeLink()
        link.start()
        central.power(.poweredOn)
        let p = FakePeripheral()
        central.emit(.discovered(p))
        central.emit(.connected(p))
        central.emit(.prepared(p, ok: true))
        central.emit(.subscribed(p, ok: false))

        let nextCentral = FakeCentral()
        nextCentral.knownToSystem[p.identifier] = p
        let next = try makeLink(central: nextCentral)
        next.start()
        nextCentral.power(.poweredOn)
        XCTAssertEqual(nextCentral.scanCount, 1)
        XCTAssertTrue(nextCentral.connects.isEmpty)
    }

    func testScansWhenSystemNoLongerKnowsRememberedDevice() throws {
        let first = try makeLink()
        _ = connected(first)
        first.stop()

        let nextCentral = FakeCentral()
        let next = try makeLink(central: nextCentral)
        next.start()
        nextCentral.power(.poweredOn)
        XCTAssertEqual(nextCentral.scanCount, 1)
    }

    // MARK: - Mất tín hiệu

    func testFiveSilentSecondsReportSignalLostAndNextFrameClearsIt() throws {
        let link = try makeLink()
        let p = connected(link)

        elapse(4.9, link)
        XCTAssertEqual(link.connection, .connected)
        elapse(0.1, link)
        XCTAssertEqual(link.connection, .signalLost)
        XCTAssertNotNil(link.latestStatus, "giữ số cuối để biết tình trạng trước lúc mất tín hiệu")

        central.emit(.statusFrame(p, frame(seq: 2)))
        XCTAssertEqual(link.connection, .connected)
        XCTAssertEqual(link.latestStatus?.seq, 2)
    }

    func testFramesKeepSignalAlive() throws {
        let link = try makeLink()
        let p = connected(link)
        for seq in 0..<10 {
            elapse(4, link)
            central.emit(.statusFrame(p, frame(seq: UInt8(seq))))
        }
        elapse(4, link)
        XCTAssertEqual(link.connection, .connected)
    }

    func testMalformedFramesDoNotCountAsSignal() throws {
        let link = try makeLink()
        let p = connected(link)
        for _ in 0..<5 {
            elapse(1, link)
            central.emit(.statusFrame(p, Data([1, 2, 3])))
        }
        XCTAssertEqual(link.connection, .signalLost)
    }

    func testSilentAfterSubscribingReportsSignalLostInsteadOfConnectingForever() throws {
        let link = try makeLink()
        let p = FakePeripheral()
        link.start()
        central.power(.poweredOn)
        central.emit(.discovered(p))
        subscribe(link, p)
        elapse(5, link)
        XCTAssertEqual(link.connection, .signalLost)
    }

    func testPairingDialogTimeDoesNotCountAsSignalLost() throws {
        let link = try makeLink()
        let p = FakePeripheral()
        link.start()
        central.power(.poweredOn)
        central.emit(.discovered(p))
        central.emit(.connected(p))
        central.emit(.prepared(p, ok: true))
        elapse(60, link)
        XCTAssertEqual(link.connection, .connecting)
    }

    func testCommandsAreRefusedWhileSignalIsLost() async throws {
        let link = try makeLink()
        _ = connected(link)
        elapse(5, link)
        do {
            try await link.send(.acknowledge)
            XCTFail("mất tín hiệu thì không gửi được")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }

    // MARK: - Mất kết nối và người dùng ngắt

    func testLostConnectionAutomaticallyConnectsAgain() throws {
        let link = try makeLink()
        let p = connected(link)
        central.connects = []

        central.emit(.disconnected(p))
        XCTAssertEqual(central.connects, [p.identifier], "kết nối treo để iOS tự nối khi vào tầm")
        guard case .disconnected(let message) = link.connection else { return XCTFail("phải báo mất kết nối") }
        XCTAssertTrue(message.contains("Mất kết nối"))

        central.emit(.connected(p))
        XCTAssertEqual(p.prepareCount, 2)
        central.emit(.prepared(p, ok: true))
        central.emit(.subscribed(p, ok: true))
        central.emit(.statusFrame(p, frame()))
        XCTAssertEqual(link.connection, .connected)
    }

    func testUserDisconnectDoesNotReconnect() throws {
        let link = try makeLink()
        let p = connected(link)
        central.connects = []

        link.stop()
        XCTAssertEqual(central.cancels, [p.identifier])
        central.emit(.disconnected(p))

        XCTAssertTrue(central.connects.isEmpty)
        guard case .disconnected(let message) = link.connection else { return XCTFail("phải đã ngắt") }
        XCTAssertTrue(message.contains("Đã ngắt"), "câu báo phải khác với mất kết nối: \(message)")
    }

    func testWatchdogIsOffAfterConnectionEnds() throws {
        let link = try makeLink()
        let p = connected(link)
        central.emit(.disconnected(p))
        let before = link.connection
        elapse(30, link)
        XCTAssertEqual(link.connection, before)
    }

    func testStartAfterUserDisconnectConnectsAgainWhileBluetoothStaysOn() throws {
        let link = try makeLink()
        let p = connected(link)
        central.knownToSystem[p.identifier] = p
        link.stop()
        central.connects = []

        link.start()
        XCTAssertEqual(central.connects, [p.identifier])
        XCTAssertEqual(link.connection, .connecting)
    }

    func testFailedConnectRetriesAfterDelayNotInTightLoop() throws {
        let link = try makeLink()
        link.start()
        central.power(.poweredOn)
        let p = FakePeripheral()
        central.emit(.discovered(p))
        central.connects = []

        central.emit(.failedToConnect(p))
        XCTAssertTrue(central.connects.isEmpty)
        elapse(4, link)
        XCTAssertTrue(central.connects.isEmpty)
        elapse(1, link)
        XCTAssertEqual(central.connects, [p.identifier])
    }

    func testPairingFailureStopsUntilRetry() throws {
        let link = try makeLink()
        link.start()
        central.power(.poweredOn)
        let p = FakePeripheral()
        central.emit(.discovered(p))
        central.emit(.connected(p))
        central.emit(.prepared(p, ok: true))
        central.connects = []

        central.emit(.subscribed(p, ok: false))
        XCTAssertEqual(central.cancels, [p.identifier])
        central.emit(.disconnected(p))
        XCTAssertTrue(central.connects.isEmpty, "nối lại sẽ hỏi mã liên tục")
        guard case .disconnected(let message) = link.connection else { return XCTFail("phải báo lỗi") }
        XCTAssertTrue(message.contains("ghép đôi"))

        link.stop()
        link.start()
        XCTAssertEqual(central.scanCount, 2, "bấm thử lại thì dò lại")
    }

    func testMissingServiceReportsPlainError() throws {
        let link = try makeLink()
        link.start()
        central.power(.poweredOn)
        let p = FakePeripheral()
        central.emit(.discovered(p))
        central.emit(.connected(p))
        central.emit(.prepared(p, ok: false))
        XCTAssertEqual(p.subscribeCount, 0)
        XCTAssertEqual(central.cancels, [p.identifier])
        guard case .disconnected = link.connection else { return XCTFail("phải báo lỗi") }
    }

    // MARK: - Khôi phục khi iOS đánh thức app

    func testRestoreTakesRememberedPeripheralAndSubscribes() throws {
        let first = try makeLink()
        let remembered = connected(first)
        first.stop()

        let nextCentral = FakeCentral()
        let link = try makeLink(central: nextCentral)
        let other = FakePeripheral(state: .connected)
        let restored = FakePeripheral(identifier: remembered.identifier, state: .connected)

        link.start()
        nextCentral.emit(.restored([other, restored]))
        XCTAssertEqual(restored.prepareCount, 0, "chưa sẵn sàng thì chưa được ra lệnh")
        nextCentral.power(.poweredOn)

        XCTAssertEqual(restored.prepareCount, 1)
        XCTAssertEqual(other.prepareCount, 0)
        XCTAssertEqual(nextCentral.scanCount, 0)
        nextCentral.emit(.prepared(restored, ok: true))
        XCTAssertEqual(restored.subscribeCount, 1)
        nextCentral.emit(.subscribed(restored, ok: true))
        nextCentral.emit(.statusFrame(restored, frame(seq: 7)))
        XCTAssertEqual(link.connection, .connected)
        XCTAssertEqual(link.latestStatus?.seq, 7)
    }

    func testRestoredPendingPeripheralKeepsWaitingForConnection() throws {
        let link = try makeLink()
        let restored = FakePeripheral(state: .connecting)
        link.start()
        central.emit(.restored([restored]))
        central.power(.poweredOn)

        XCTAssertEqual(central.connects, [restored.identifier])
        XCTAssertEqual(central.scanCount, 0)
        central.emit(.connected(restored))
        XCTAssertEqual(restored.prepareCount, 1)
    }

    func testRestoredPeripheralLostWhileBluetoothOffIsNotUsedAgain() throws {
        let link = try makeLink()
        let stale = FakePeripheral(state: .connected)
        link.start()
        central.emit(.restored([stale]))
        central.power(.poweredOff)
        central.power(.poweredOn)
        XCTAssertEqual(stale.prepareCount, 0)
        XCTAssertEqual(central.scanCount, 1)
    }

    // MARK: - Nhật ký

    func testReadsLogAfterEveryConnection() throws {
        let link = try makeLink()
        let p = connected(link)
        XCTAssertEqual(p.logReads, 1)
        central.emit(.logFrame(p, logFrame))
        XCTAssertEqual(link.latestLog?.bootId, 0x1234)

        central.emit(.disconnected(p))
        subscribe(link, p)
        XCTAssertEqual(p.logReads, 2)
    }

    func testReadLogReturnsDecodedFrame() async throws {
        let link = try makeLink()
        let p = connected(link)
        central.emit(.logFrame(p, logFrame))

        async let log = link.readLog()
        await settle()
        XCTAssertEqual(p.logReads, 2)
        central.emit(.logFrame(p, logFrame))
        let result = try await log
        XCTAssertEqual(result.bootId, 0x1234)
        XCTAssertEqual(result.events, [LogEvent(uptimeSec: 5, type: 7, arg: 0, value: 0)])
        XCTAssertEqual(result.events.first?.kind, .powerOn)
    }

    func testReadLogFailsPlainlyOnBrokenFrameAndLostConnection() async throws {
        let link = try makeLink()
        let p = connected(link)
        central.emit(.logFrame(p, logFrame))

        async let broken: EventLog = link.readLog()
        await settle()
        central.emit(.logFrame(p, nil))
        do {
            _ = try await broken
            XCTFail("đọc lỗi phải báo")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .logUnreadable)
        }

        async let hanging: EventLog = link.readLog()
        await settle()
        central.emit(.disconnected(p))
        do {
            _ = try await hanging
            XCTFail("mất kết nối thì lời gọi phải kết thúc, không treo")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }

    // MARK: - Lệnh

    func testSendWritesProtocolPayloadAndWaitsForResponse() async throws {
        let link = try makeLink()
        let p = connected(link)

        async let sent: Void = link.send(.setParked(true))
        await settle()
        XCTAssertEqual(p.written, [Data([1, 1])])
        central.emit(.commandWritten(p, ok: true))
        try await sent
    }

    func testRejectedWriteReportsFailure() async throws {
        let link = try makeLink()
        let p = connected(link)

        async let sent: Void = link.send(.acknowledge)
        await settle()
        central.emit(.commandWritten(p, ok: false))
        do {
            try await sent
            XCTFail("ghi lỗi phải báo")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .commandFailed)
        }
    }

    func testDisconnectDuringWriteEndsTheCall() async throws {
        let link = try makeLink()
        let p = connected(link)

        async let sent: Void = link.send(.acknowledge)
        await settle()
        central.emit(.disconnected(p))
        do {
            try await sent
            XCTFail("mất kết nối thì lệnh không tới xe")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }

    func testSendBeforeConnectingThrows() async throws {
        let link = try makeLink()
        do {
            try await link.send(.acknowledge)
            XCTFail("chưa nối thì không gửi được")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
    }

    // MARK: - Khung sai phiên bản

    func testWrongVersionRequiresFirmwareUpdateAndDropsOldNumbers() async throws {
        let link = try makeLink()
        let p = connected(link)
        central.emit(.statusFrame(p, frame(version: 2)))

        XCTAssertEqual(link.connection, .needsFirmwareUpdate)
        XCTAssertNil(link.latestStatus)
        do {
            try await link.send(.acknowledge)
            XCTFail("sai phiên bản thì không gửi lệnh")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .needsFirmwareUpdate)
        }
        elapse(10, link)
        XCTAssertEqual(link.connection, .needsFirmwareUpdate)
    }

    // MARK: - Tình trạng Bluetooth của máy

    func testUnsupportedBluetoothReportsClearlyInsteadOfHanging() async throws {
        central.state = .unsupported
        let link = try makeLink()
        link.start()

        XCTAssertEqual(central.activateCount, 1)
        guard case .disconnected(let message) = link.connection else { return XCTFail("không được treo ở Đang kết nối") }
        XCTAssertTrue(message.contains("Bluetooth"))
        XCTAssertTrue(message.contains("Mô phỏng"))
        XCTAssertEqual(central.scanCount, 0)
        do {
            try await link.send(.acknowledge)
            XCTFail("không có Bluetooth thì không gửi được")
        } catch {
            XCTAssertEqual(error as? DeviceLinkError, .notConnected)
        }
        link.stop()
    }

    func testUnauthorizedAndOffAreToldApart() throws {
        let link = try makeLink()
        link.start()
        central.power(.unauthorized)
        guard case .disconnected(let denied) = link.connection else { return XCTFail("phải báo") }
        XCTAssertTrue(denied.contains("được phép"))
        central.power(.poweredOff)
        guard case .disconnected(let off) = link.connection else { return XCTFail("phải báo") }
        XCTAssertTrue(off.contains("đang tắt"))
    }

    func testBluetoothTurnedOffMidSessionThenOnReconnects() throws {
        let link = try makeLink()
        let p = connected(link)
        central.knownToSystem[p.identifier] = p
        central.connects = []

        central.power(.poweredOff)
        guard case .disconnected = link.connection else { return XCTFail("phải báo Bluetooth tắt") }
        elapse(30, link)
        XCTAssertNotEqual(link.connection, .signalLost)

        central.power(.poweredOn)
        XCTAssertEqual(central.connects, [p.identifier])
        XCTAssertEqual(link.connection, .connecting)
    }

    func testStopBeforeBluetoothReadySendsNoCommands() throws {
        let link = try makeLink()
        link.start()
        link.stop()
        XCTAssertEqual(central.stopScanCount, 0)
        central.power(.poweredOn)
        XCTAssertEqual(central.scanCount, 0)
    }

    // MARK: - Lắp vào app

    func testWithoutMockDeviceFactoryChoosesBluetooth() {
        XCTAssertTrue(DeviceLinkFactory.make(arguments: ["App"], environment: [:]) is BluetoothLink)
    }

    func testRunningTickerReportsSignalLostOnItsOwn() async throws {
        let ticks = expectation(description: "nhịp đồng hồ")
        ticks.assertForOverFulfill = false
        var silent = false
        let link = BluetoothLink(central: central, defaults: try makeDefaults(),
                                 now: { [unowned self] in clock },
                                 sleeper: { _ in
                                     await Task.yield()
                                     ticks.fulfill()
                                 })
        let p = connected(link)
        clock = clock.advanced(by: .seconds(5))
        await fulfillment(of: [ticks], timeout: 5)
        for _ in 0..<2000 where !silent {
            silent = link.connection == .signalLost
            await Task.yield()
        }
        XCTAssertTrue(silent, "không có khung nào thì đồng hồ thật phải báo mất tín hiệu")
        central.emit(.statusFrame(p, frame()))
        link.stop()
    }

    func testInfoPlistDeclaresBackgroundBluetooth() throws {
        let info = try XCTUnwrap(Bundle(for: VehicleMonitor.self).infoDictionary)
        XCTAssertEqual(info["UIBackgroundModes"] as? [String], ["bluetooth-central"])
        let reason = try XCTUnwrap(info["NSBluetoothAlwaysUsageDescription"] as? String)
        XCTAssertFalse(reason.isEmpty)
    }
}
