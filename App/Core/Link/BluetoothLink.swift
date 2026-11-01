import Foundation

/// Canh khoảng im lặng giữa hai khung trạng thái. Mạch gửi mỗi giây một khung.
nonisolated struct SignalWatch {
    static let timeout: Duration = .seconds(5)

    private var lastHeard: ContinuousClock.Instant?

    mutating func heard(at now: ContinuousClock.Instant) { lastHeard = now }
    mutating func reset() { lastHeard = nil }

    func isLost(at now: ContinuousClock.Instant) -> Bool {
        lastHeard.map { $0.duration(to: now) >= Self.timeout } ?? false
    }
}

/// Bản Bluetooth thật của `DeviceLink`. Mọi quyết định nằm ở đây, CoreBluetooth ở sau `BLECentral`.
///
/// Đồng hồ tiêm được: `sleeper` là cách chờ mỗi nhịp; `nil` thì không tự chạy, test gọi `tick()`.
/// `stop()` là người dùng chủ động ngắt: thả mạch ra nên tin `disconnected` đến sau bị bỏ qua, không nối lại.
final class BluetoothLink: DeviceLink {
    private nonisolated enum Message {
        static let idle = "Chưa nối thiết bị nào."
        static let userStopped = "Đã ngắt kết nối với xe."
        static let lost = "Mất kết nối với xe. App sẽ tự nối lại khi bạn lại gần xe."
        static let connectFailed = "Không nối được với xe. App sẽ thử lại."
        static let notOurDevice = "Thiết bị này không phải bộ Xe An Toàn. Hãy kiểm tra mạch rồi thử lại."
        static let pairingFailed = "Không ghép đôi được với xe. Hãy kiểm tra mã ghép đôi rồi thử lại."
        static let bluetoothOff = "Bluetooth đang tắt. Hãy bật Bluetooth để nhận dữ liệu từ xe."
        static let unauthorized = "App chưa được phép dùng Bluetooth. Hãy bật trong Cài đặt của iPhone."
        static let unsupported = "Máy này không dùng được Bluetooth. Hãy chọn bản Mô phỏng để xem thử."
    }

    private static let deviceKey = "bluetooth.deviceID"
    private static let retryDelay: Duration = .seconds(5)

    let isSimulated = false
    private(set) var connection = LinkConnection.disconnected(Message.idle)
    private(set) var latestStatus: DeviceStatus?
    /// Nhật ký đọc được lần gần nhất, tự đọc sau mỗi lần nối.
    private(set) var latestLog: EventLog?

    private let central: any BLECentral
    private let defaults: UserDefaults
    private let now: () -> ContinuousClock.Instant
    private let sleeper: SimulatedLink.Sleeper?
    private let connectionHub = StreamHub<LinkConnection>()
    private let statusHub = StreamHub<DeviceStatus>()

    private var started = false
    private var ticker: Task<Void, Never>?
    private var peripheral: (any BLEPeripheral)?
    private var watch = SignalWatch()
    private var retryAt: ContinuousClock.Instant?
    private var logReadPending = false
    private var logWaiters: [CheckedContinuation<EventLog, Error>] = []
    private var writeWaiters: [CheckedContinuation<Void, Error>] = []

    private var rememberedID: UUID? {
        get { defaults.string(forKey: Self.deviceKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Self.deviceKey) }
    }

    /// Quên mạch đã nhớ: lần nối sau dò lại từ đầu. Ghép đôi trong iOS phải xoá ở Cài đặt.
    static func forgetRememberedDevice(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: deviceKey)
    }

    init(central: any BLECentral,
         defaults: UserDefaults = .standard,
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
         sleeper: SimulatedLink.Sleeper? = SimulatedLink.realTime) {
        self.central = central
        self.defaults = defaults
        self.now = now
        self.sleeper = sleeper
        central.onEvent = { [weak self] in self?.handle($0) }
    }

    func start() {
        guard !started else { return }
        started = true
        setConnection(.connecting)
        central.activate()
        adapterChanged(central.state)
        guard let sleeper else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await sleeper(.seconds(1)) } catch { return }
                self?.tick()
            }
        }
    }

    func stop() {
        guard started else { return }
        started = false
        ticker?.cancel()
        ticker = nil
        if central.state == .poweredOn {
            central.stopScan()
            if let peripheral { central.cancel(peripheral) }
        }
        release()
        setConnection(.disconnected(Message.userStopped))
    }

    /// Nhịp đều: kiểm tra mất tín hiệu và lần thử nối lại đang hẹn.
    func tick() {
        guard started else { return }
        let time = now()
        if let retryAt, time >= retryAt {
            self.retryAt = nil
            if let peripheral { central.connect(peripheral) }
        }
        // Đang cập nhật firmware thì câu đó quan trọng hơn: app vốn đã không đọc được mạch này
        if connection == .connected || connection == .connecting, watch.isLost(at: time) {
            setConnection(.signalLost)
        }
    }

    func connectionUpdates() -> AsyncStream<LinkConnection> { connectionHub.stream(current: connection) }
    func statusUpdates() -> AsyncStream<DeviceStatus> { statusHub.stream(current: latestStatus) }

    func send(_ command: DeviceCommand) async throws {
        let target = try usablePeripheral()
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
            writeWaiters.append(waiter)
            target.writeCommand(command.payload)
        }
    }

    func readLog() async throws -> EventLog {
        _ = try usablePeripheral()
        return try await withCheckedThrowingContinuation { waiter in
            logWaiters.append(waiter)
            requestLog()
        }
    }

    // MARK: - Tin từ Bluetooth

    private func handle(_ event: BLEEvent) {
        guard started else { return }
        switch event {
        case .stateChanged(let state):
            adapterChanged(state)
        case .restored(let peripherals):
            // Chưa được ra lệnh trước khi Bluetooth sẵn sàng; `resume()` làm tiếp
            let remembered = rememberedID
            peripheral = peripherals.first { $0.identifier == remembered } ?? peripherals.first
        case .discovered(let found):
            guard peripheral == nil else { return }
            central.stopScan()
            connect(found)
        case .connected(let p):
            if p === peripheral { beginSession(p) }
        case .failedToConnect(let p):
            guard p === peripheral else { return }
            // Không nối lại ngay: lỗi lặp lại sẽ thành vòng lặp không nghỉ
            setConnection(.disconnected(Message.connectFailed))
            retryAt = now().advanced(by: Self.retryDelay)
        case .disconnected(let p):
            guard p === peripheral else { return }
            endSession()
            setConnection(.disconnected(Message.lost))
            central.connect(p)
        case .prepared(let p, let ok):
            guard p === peripheral else { return }
            if ok { p.subscribeStatus() } else { giveUp(Message.notOurDevice) }
        case .subscribed(let p, let ok):
            guard p === peripheral else { return }
            // Nối lại sẽ hỏi mã liên tục nên dừng, chờ người dùng bấm thử lại
            guard ok else { return giveUp(Message.pairingFailed) }
            rememberedID = p.identifier
            watch.heard(at: now())
            requestLog()
        case .statusFrame(let p, let data):
            if p === peripheral { receive(data) }
        case .logFrame(let p, let data):
            if p === peripheral { receiveLog(data) }
        case .commandWritten(let p, let ok):
            guard p === peripheral, !writeWaiters.isEmpty else { return }
            let waiter = writeWaiters.removeFirst()
            if ok { waiter.resume() } else { waiter.resume(throwing: DeviceLinkError.commandFailed) }
        }
    }

    private func adapterChanged(_ state: BLEAdapterState) {
        guard started else { return }
        switch state {
        case .poweredOn:
            resume()
        case .unknown:
            break
        case .resetting:
            // Mọi kết nối đã mất, iOS không báo `disconnected` và đối tượng mạch cũ hết hiệu lực
            release()
            setConnection(.connecting)
        case .poweredOff:
            release()
            setConnection(.disconnected(Message.bluetoothOff))
        case .unauthorized:
            release()
            setConnection(.disconnected(Message.unauthorized))
        case .unsupported:
            release()
            setConnection(.disconnected(Message.unsupported))
        }
    }

    private func resume() {
        setConnection(.connecting)
        if let peripheral {
            // Mạch khôi phục được: đã nối thì đăng ký lại, chưa nối thì giữ kết nối treo
            if peripheral.state == .connected { beginSession(peripheral) } else { central.connect(peripheral) }
        } else if let known = rememberedID.flatMap(central.retrievePeripheral) {
            connect(known)
        } else {
            central.scan()
        }
    }

    private func connect(_ target: any BLEPeripheral) {
        peripheral = target
        central.connect(target)
    }

    private func beginSession(_ p: any BLEPeripheral) {
        retryAt = nil
        setConnection(.connecting)
        p.prepare()
    }

    private func receive(_ data: Data) {
        // Khung hỏng coi như không nhận được, không tính là còn tín hiệu
        guard let decoded = DeviceStatus.decode(data) else { return }
        watch.heard(at: now())
        switch decoded {
        case .frame(let status):
            latestStatus = status
            setConnection(.connected)
            statusHub.yield(status)
        case .needsFirmwareUpdate:
            latestStatus = nil
            setConnection(.needsFirmwareUpdate)
        }
    }

    private func requestLog() {
        guard !logReadPending, let peripheral else { return }
        logReadPending = true
        peripheral.readLog()
    }

    private func receiveLog(_ data: Data?) {
        logReadPending = false
        let waiters = logWaiters
        logWaiters = []
        switch data.flatMap(EventLog.decode) {
        case .frame(let log):
            latestLog = log
            waiters.forEach { $0.resume(returning: log) }
        case .needsFirmwareUpdate:
            waiters.forEach { $0.resume(throwing: DeviceLinkError.needsFirmwareUpdate) }
        case nil:
            waiters.forEach { $0.resume(throwing: DeviceLinkError.logUnreadable) }
        }
    }

    private func usablePeripheral() throws -> any BLEPeripheral {
        switch connection {
        case .needsFirmwareUpdate:
            throw DeviceLinkError.needsFirmwareUpdate
        case .connected:
            guard let peripheral else { throw DeviceLinkError.notConnected }
            return peripheral
        case .connecting, .signalLost, .disconnected:
            throw DeviceLinkError.notConnected
        }
    }

    /// Lỗi không tự hết: thả mạch ra, không nối lại tới khi người dùng thử lại.
    private func giveUp(_ message: String) {
        if let peripheral { central.cancel(peripheral) }
        release()
        setConnection(.disconnected(message))
    }

    private func release() {
        endSession()
        peripheral = nil
    }

    /// Lời hứa nào còn treo đều phải trả, kết nối đã mất thì không còn phản hồi nào tới.
    private func endSession() {
        watch.reset()
        retryAt = nil
        logReadPending = false
        let logs = logWaiters
        let writes = writeWaiters
        logWaiters = []
        writeWaiters = []
        logs.forEach { $0.resume(throwing: DeviceLinkError.notConnected) }
        writes.forEach { $0.resume(throwing: DeviceLinkError.notConnected) }
    }

    private func setConnection(_ new: LinkConnection) {
        guard new != connection else { return }
        connection = new
        connectionHub.yield(new)
    }
}
