import Foundation
import Observation

/// Cầu từ `VehicleMonitor` sang kho: nhận khung và trạng thái nối, đọc nhật ký mỗi lần nối lại.
@MainActor
@Observable
final class HistoryFeed {
    let store: HistoryStore
    private(set) var isReadingLog = false
    private(set) var logFailure: String?

    @ObservationIgnored private var needsLog = true
    @ObservationIgnored private var wasLost = false
    @ObservationIgnored private var wasConnected = false

    init(store: HistoryStore) {
        self.store = store
    }

    func connectionChanged(_ connection: LinkConnection, simulated: Bool, at now: Date = .now) {
        if connection == .connected {
            // Đọc ở khung đầu tiên sau khi nối: cần `uptimeSec` mới để đổi ra giờ thật
            if !wasConnected { needsLog = true }
            wasConnected = true
            return
        }
        store.forgetLastFrame()
        if wasConnected {
            store.addLinkEvent(code: HistoryAppEvent.linkLost, at: now, simulated: simulated)
            wasLost = true
        }
        wasConnected = false
    }

    func received(_ status: DeviceStatus, from link: any DeviceLink, at now: Date = .now) async {
        store.record(status, at: now, simulated: link.isSimulated)
        guard needsLog else { return }
        needsLog = false
        await readLog(from: link, latest: status, at: now)
    }

    /// Bật kịch bản: thiết bị mô phỏng khởi động lại nên phải đọc lại nhật ký từ đầu.
    func scenarioStarted(_ scenario: SimulatedScenario, at now: Date = .now) {
        store.seedSimulated(scenario, now: now)
        needsLog = true
    }

    /// Đổi sang thiết bị khác: nhật ký của nó chưa đọc, và khung cũ không được so với khung mới.
    func linkSwitched() {
        store.forgetLastFrame()
        needsLog = true
        wasConnected = false
        wasLost = false
        logFailure = nil
    }

    /// Thử lại từ màn Lịch sử.
    func retryLog(from link: any DeviceLink, latest: DeviceStatus?, at now: Date = .now) async {
        guard logFailure != nil, let latest else { return }
        await readLog(from: link, latest: latest, at: now)
    }

    private func readLog(from link: any DeviceLink, latest: DeviceStatus, at now: Date) async {
        isReadingLog = true
        defer { isReadingLog = false }
        do {
            let log = try await link.readLog()
            let added = store.importLog(log, latest: latest, receivedAt: now, simulated: link.isSimulated)
            logFailure = nil
            if wasLost {
                store.addLinkEvent(code: HistoryAppEvent.linkRestored, value: added, at: now,
                                   simulated: link.isSimulated)
                wasLost = false
            }
        } catch {
            logFailure = "Chưa đọc được nhật ký thiết bị."
        }
    }
}
