import Foundation
import Observation
import SwiftData

@Model
final class HistorySampleRecord {
    var at: Date
    var coPpm: Int
    var flammablePpm: Int
    /// Mọi truy vấn đều lọc theo cờ này: mô phỏng không được lẫn vào lịch sử thật.
    var simulated: Bool

    init(at: Date, coPpm: Int, flammablePpm: Int, simulated: Bool) {
        self.at = at
        self.coPpm = coPpm
        self.flammablePpm = flammablePpm
        self.simulated = simulated
    }
}

@Model
final class HistoryEventRecord {
    /// Nhật ký: (nguồn, `bootId`, `uptimeSec`, `type`) theo docs/GIAO_THUC_BLE.md. Sự kiện khác: mã ngẫu nhiên.
    @Attribute(.unique) var key: String
    var at: Date
    var code: Int
    var arg: Int
    var value: Int
    var fromDeviceLog: Bool
    var simulated: Bool

    init(key: String, at: Date, code: Int, arg: Int, value: Int, fromDeviceLog: Bool, simulated: Bool) {
        self.key = key
        self.at = at
        self.code = code
        self.arg = arg
        self.value = value
        self.fromDeviceLog = fromDeviceLog
        self.simulated = simulated
    }
}

/// Kho lịch sử trên máy. Lỗi kho chỉ nằm ở `failure`, không bao giờ chặn giám sát và báo động.
@MainActor
@Observable
final class HistoryStore {
    static let sampleInterval: TimeInterval = 10
    static let retention: TimeInterval = HistoryRange.week.seconds
    private static let pruneInterval: TimeInterval = 3600
    /// Khung báo ngay, nhật ký đổi uptime ra giờ lệch vài giây: trong cửa sổ này là cùng một sự kiện.
    private static let sameEventWindow: TimeInterval = 5

    private(set) var failure: String?
    /// Tăng mỗi lần kho đổi, để màn đọc lại.
    private(set) var revision = 0

    @ObservationIgnored private let open: () throws -> ModelContainer
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var lastSampleAt: [Bool: Date] = [:]
    @ObservationIgnored private var lastPruneAt: Date?
    @ObservationIgnored private var lastFrame: DeviceStatus?

    init(open: @escaping () throws -> ModelContainer) {
        self.open = open
        connect()
    }

    static func live() -> HistoryStore { HistoryStore(open: { try makeContainer(inMemory: false) }) }
    static func inMemory() -> HistoryStore { HistoryStore(open: { try makeContainer(inMemory: true) }) }

    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        try ModelContainer(for: HistorySampleRecord.self, HistoryEventRecord.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory))
    }

    private func connect() {
        do {
            let container = try open()
            self.container = container
            context = ModelContext(container)
            failure = nil
        } catch {
            failure = "Không mở được lịch sử trên máy."
        }
    }

    /// Nút Thử lại: mở lại kho nếu chưa mở được, xoá lỗi cũ để màn đọc lại.
    func retry() {
        if context == nil { connect() } else { failure = nil }
        revision += 1
    }

    // MARK: Ghi

    /// Quên khung trước. Sau khi mất nối, khác biệt giữa hai khung không còn là thời điểm đổi thật;
    /// lúc đổi thật nằm trong nhật ký.
    func forgetLastFrame() { lastFrame = nil }

    /// Trả về có ghi mẫu mới hay không. Sự kiện đổi từ khung được ghi ở mọi khung.
    @discardableResult
    func record(_ status: DeviceStatus, at now: Date, simulated: Bool) -> Bool {
        guard let context else { return false }
        let previous = lastFrame
        lastFrame = status
        if let previous { addFrameEvents(from: previous, to: status, at: now, simulated: simulated) }

        guard status.gasValid, isSampleDue(at: now, simulated: simulated) else {
            save()
            return false
        }
        context.insert(HistorySampleRecord(at: now, coPpm: Int(status.coPpm),
                                           flammablePpm: Int(status.flammablePpm), simulated: simulated))
        lastSampleAt[simulated] = now
        if lastPruneAt.map({ now.timeIntervalSince($0) >= Self.pruneInterval || now < $0 }) ?? true {
            prune(now: now)
        }
        save()
        return true
    }

    /// Đọc nhật ký và trả số sự kiện mới. `latest` là khung nhận lúc `receivedAt`, cùng lần bật nguồn với nhật ký.
    @discardableResult
    func importLog(_ log: EventLog, latest: DeviceStatus, receivedAt: Date, simulated: Bool) -> Int {
        guard context != nil else { return 0 }
        let cutoff = receivedAt.addingTimeInterval(-Self.retention)
        var added = 0
        for event in log.events {
            // Tính bằng Int để `uptimeSec` u32 không tràn; mới hơn khung thì coi là vừa xảy ra
            let age = max(0, Int(latest.uptimeSec) - Int(event.uptimeSec))
            let at = receivedAt.addingTimeInterval(-Double(age))
            guard at >= cutoff else { continue }
            let key = "\(simulated ? "sim" : "dev")-\(log.bootId)-\(event.uptimeSec)-\(event.type)"
            guard !exists(key: key),
                  !alreadySeenInFrame(event: event, at: at, simulated: simulated) else { continue }
            insertEvent(key: key, at: at, code: Int(event.type), arg: Int(event.arg), value: Int(event.value),
                        fromDeviceLog: true, simulated: simulated)
            added += 1
        }
        save()
        return added
    }

    func addLinkEvent(code: Int, value: Int = 0, at now: Date, simulated: Bool) {
        insertEvent(key: UUID().uuidString, at: now, code: code, arg: 0, value: value,
                    fromDeviceLog: false, simulated: simulated)
        save()
    }

    /// Sự kiện do app tự sinh có kèm tham số (báo người thân).
    func addAppEvent(code: Int, arg: Int = 0, value: Int = 0, at now: Date, simulated: Bool) {
        insertEvent(key: UUID().uuidString, at: now, code: code, arg: arg, value: value,
                    fromDeviceLog: false, simulated: simulated)
        save()
    }

    /// Thay toàn bộ dữ liệu mô phỏng bằng lịch sử mẫu của kịch bản. Dữ liệu thật không bị đụng tới.
    func seedSimulated(_ scenario: SimulatedScenario, now: Date) {
        guard let context else { return }
        deleteRecords(olderThan: .distantFuture, simulated: true)
        lastSampleAt[true] = nil
        lastFrame = nil
        for point in SimulatedHistory.samples(for: scenario, now: now) {
            context.insert(HistorySampleRecord(at: point.at, coPpm: point.coPpm,
                                               flammablePpm: point.flammablePpm, simulated: true))
        }
        for event in SimulatedHistory.events(for: scenario, now: now) {
            insertEvent(key: UUID().uuidString, at: event.at, code: Int(event.type.rawValue), arg: event.arg,
                        value: event.value, fromDeviceLog: true, simulated: true)
        }
        save()
    }

    /// Xoá mọi thứ quá 7 ngày, cả thật lẫn mô phỏng.
    func prune(now: Date) {
        lastPruneAt = now
        let cutoff = now.addingTimeInterval(-Self.retention)
        deleteRecords(olderThan: cutoff, simulated: false)
        deleteRecords(olderThan: cutoff, simulated: true)
        save()
    }

    // MARK: Đọc

    func samples(since start: Date, simulated: Bool) -> [HistoryPoint] {
        let predicate = #Predicate<HistorySampleRecord> { $0.simulated == simulated && $0.at >= start }
        let records = fetch(FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.at)]))
        return records.map { HistoryPoint(at: $0.at, coPpm: $0.coPpm, flammablePpm: $0.flammablePpm) }
    }

    /// Mới nhất trước, như dòng thời gian trên màn.
    func events(since start: Date, simulated: Bool) -> [HistoryEntry] {
        let predicate = #Predicate<HistoryEventRecord> { $0.simulated == simulated && $0.at >= start }
        let records = fetch(FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.at, order: .reverse)]))
        return records.map {
            HistoryEntry(id: $0.key, at: $0.at, code: $0.code, arg: $0.arg, value: $0.value,
                         fromDeviceLog: $0.fromDeviceLog)
        }
    }

    func hasData(simulated: Bool) -> Bool {
        guard let context else { return false }
        var samples = FetchDescriptor(predicate: #Predicate<HistorySampleRecord> { $0.simulated == simulated })
        samples.fetchLimit = 1
        var events = FetchDescriptor(predicate: #Predicate<HistoryEventRecord> { $0.simulated == simulated })
        events.fetchLimit = 1
        do {
            return try context.fetchCount(samples) + context.fetchCount(events) > 0
        } catch {
            failure = Self.readFailure
            return false
        }
    }

    func snapshot(range: HistoryRange, simulated: Bool, now: Date) -> HistorySnapshot {
        let start = range.start(now: now)
        return HistorySnapshot.make(samples: samples(since: start, simulated: simulated),
                                    events: events(since: start, simulated: simulated),
                                    range: range, now: now, hasOlderData: hasData(simulated: simulated))
    }

    // MARK: Riêng

    private static let readFailure = "Không đọc được lịch sử trên máy."
    private static let writeFailure = "Không lưu được lịch sử trên máy."

    private func isSampleDue(at now: Date, simulated: Bool) -> Bool {
        if lastSampleAt[simulated] == nil {
            var latest = FetchDescriptor(predicate: #Predicate<HistorySampleRecord> { $0.simulated == simulated },
                                         sortBy: [SortDescriptor(\.at, order: .reverse)])
            latest.fetchLimit = 1
            lastSampleAt[simulated] = fetch(latest).first?.at
        }
        guard let last = lastSampleAt[simulated] else { return true }
        // Đồng hồ máy bị chỉnh lùi thì ghi tiếp, không chờ tới giờ cũ
        return now < last || now.timeIntervalSince(last) >= Self.sampleInterval
    }

    private func addFrameEvents(from old: DeviceStatus, to new: DeviceStatus, at now: Date, simulated: Bool) {
        var changes: [(type: LogEventType, arg: Int, value: Int)] = []
        if old.alarm != new.alarm { changes.append((.alarmChanged, Int(new.alarm.rawValue), Int(new.coPpm))) }
        if old.parked != new.parked { changes.append((.parkChanged, new.parked ? 1 : 0, 0)) }
        if new.gasFault, !old.gasFault { changes.append((.sensorFault, 0, 0)) }
        if new.radarSilent, !old.radarSilent { changes.append((.sensorFault, 1, 0)) }
        for change in changes {
            let code = Int(change.type.rawValue)
            guard !hasEvent(code: code, arg: change.arg, near: now, simulated: simulated) else { continue }
            insertEvent(key: UUID().uuidString, at: now, code: code, arg: change.arg, value: change.value,
                        fromDeviceLog: false, simulated: simulated)
        }
    }

    /// Chỉ so với sự kiện lấy từ khung. Hai mục nhật ký là cùng một sự kiện khi trùng khoá, không phải khi gần giờ:
    /// cùng `uptimeSec` ở hai lần bật nguồn khác nhau đổi ra cùng một giờ.
    private func alreadySeenInFrame(event: LogEvent, at: Date, simulated: Bool) -> Bool {
        hasEvent(code: Int(event.type), arg: Int(event.arg), near: at, simulated: simulated, frameOnly: true)
    }

    private func hasEvent(code: Int, arg: Int, near date: Date, simulated: Bool, frameOnly: Bool = false) -> Bool {
        let from = date.addingTimeInterval(-Self.sameEventWindow)
        let to = date.addingTimeInterval(Self.sameEventWindow)
        let allowLog = !frameOnly
        let predicate = #Predicate<HistoryEventRecord> {
            $0.simulated == simulated && $0.code == code && $0.arg == arg && $0.at >= from && $0.at <= to
                && ($0.fromDeviceLog == false || allowLog)
        }
        return !fetch(FetchDescriptor(predicate: predicate)).isEmpty
    }

    private func exists(key: String) -> Bool {
        !fetch(FetchDescriptor(predicate: #Predicate<HistoryEventRecord> { $0.key == key })).isEmpty
    }

    private func insertEvent(key: String, at: Date, code: Int, arg: Int, value: Int,
                             fromDeviceLog: Bool, simulated: Bool) {
        context?.insert(HistoryEventRecord(key: key, at: at, code: code, arg: arg, value: value,
                                           fromDeviceLog: fromDeviceLog, simulated: simulated))
    }

    private func deleteRecords(olderThan cutoff: Date, simulated: Bool) {
        let samples = #Predicate<HistorySampleRecord> { $0.simulated == simulated && $0.at < cutoff }
        let events = #Predicate<HistoryEventRecord> { $0.simulated == simulated && $0.at < cutoff }
        fetch(FetchDescriptor(predicate: samples)).forEach { context?.delete($0) }
        fetch(FetchDescriptor(predicate: events)).forEach { context?.delete($0) }
    }

    private func fetch<Record: PersistentModel>(_ descriptor: FetchDescriptor<Record>) -> [Record] {
        guard let context else { return [] }
        do {
            return try context.fetch(descriptor)
        } catch {
            failure = Self.readFailure
            return []
        }
    }

    private func save() {
        guard let context, context.hasChanges else { return }
        do {
            try context.save()
            revision += 1
        } catch {
            context.rollback()
            failure = Self.writeFailure
        }
    }
}
