import Foundation

/// Bản Mô phỏng của `DeviceLink`: chạy cách demo và test khi không có mạch.
/// Đồng hồ tiêm được: `sleeper` là cách chờ mỗi nhịp; `nil` thì không tự chạy, test gọi `advance(seconds:)`.
final class SimulatedLink: DeviceLink {
    typealias Sleeper = @Sendable (Duration) async throws -> Void

    nonisolated static let realTime: Sleeper = { try await Task.sleep(for: $0) }

    let isSimulated = true
    private(set) var scenario: SimulatedScenario
    private(set) var connection = LinkConnection.connecting
    private(set) var latestStatus: DeviceStatus?

    private let sleeper: Sleeper?
    private let connectionHub = StreamHub<LinkConnection>()
    private let statusHub = StreamHub<DeviceStatus>()
    private var device: SimulatedDevice
    private var bootId: UInt16 = 0x5A17
    private var elapsedSec = 0
    private var personLeft = false
    private var started = false
    private var ticker: Task<Void, Never>?

    private var nowMs: Int { elapsedSec * 1000 }
    private var reading: SimulatedReading { scenario.reading(atSec: elapsedSec, personLeft: personLeft) }

    init(scenario: SimulatedScenario = .normal, sleeper: Sleeper? = SimulatedLink.realTime) {
        self.scenario = scenario
        self.sleeper = sleeper
        device = SimulatedDevice(bootId: bootId, parkedForSec: scenario.parkedForSec)
    }

    func start() {
        guard !started else { return }
        started = true
        setConnection(.connected)
        step()
        guard let sleeper else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await sleeper(.seconds(1)) } catch { return }
                guard let self else { return }
                self.advance(seconds: 1)
            }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        started = false
        setConnection(.disconnected("Đã dừng bản mô phỏng."))
    }

    /// Chuyển sang kịch bản khác, thiết bị mô phỏng khởi động lại từ đầu.
    func run(_ scenario: SimulatedScenario) {
        self.scenario = scenario
        bootId &+= 1
        device = SimulatedDevice(bootId: bootId, parkedForSec: scenario.parkedForSec)
        elapsedSec = 0
        personLeft = false
        latestStatus = nil
        guard started else { return }
        setConnection(.connected)
        step()
    }

    /// Cho thời gian mô phỏng trôi đi, mỗi giây một nhịp và một khung trạng thái như mạch thật.
    func advance(seconds: Int) {
        guard started else { return }
        for _ in 0..<max(0, seconds) {
            elapsedSec += 1
            if scenario.disconnectsAtSec == elapsedSec {
                setConnection(.disconnected("Mất kết nối với xe. Hãy lại gần xe và kiểm tra nguồn của mạch."))
            }
            step()
        }
    }

    func connectionUpdates() -> AsyncStream<LinkConnection> { connectionHub.stream(current: connection) }
    func statusUpdates() -> AsyncStream<DeviceStatus> { statusHub.stream(current: latestStatus) }

    func send(_ command: DeviceCommand) async throws {
        guard connection == .connected else { throw DeviceLinkError.notConnected }
        let hadPersonAlarm = device.personAlarm
        device.apply(command, nowMs: nowMs)
        // Đã xác nhận nghĩa là có người lớn tới đưa người ra khỏi xe
        if command == .acknowledge && hadPersonAlarm { personLeft = true }
        step()
    }

    func readLog() async throws -> EventLog {
        guard connection == .connected else { throw DeviceLinkError.notConnected }
        return device.log
    }

    private func step() {
        device.tick(nowMs: nowMs, reading: reading)
        guard connection == .connected else { return }
        let frame = device.nextFrame(nowMs: nowMs)
        latestStatus = frame
        statusHub.yield(frame)
    }

    private func setConnection(_ new: LinkConnection) {
        guard new != connection else { return }
        connection = new
        connectionHub.yield(new)
    }
}
