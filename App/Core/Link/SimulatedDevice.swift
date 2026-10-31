import Foundation

/// Bản Swift của `CarSafety/engine.cpp`: cùng ngưỡng, cùng thứ tự quyết định, để demo và test
/// thấy đúng hành vi của mạch. Sửa logic firmware thì sửa cả đây. Thời gian truyền qua tham số.
/// Riêng tự đỗ xe khi mất Bluetooth không chạy ở đây: bản mô phỏng không có đường nối lại.
nonisolated struct SimulatedDevice: Sendable {
    // Các số trong CarSafety/config.h
    private static let coWarnPpm = 50.0
    private static let coDangerPpm = 200.0
    private static let flammableWarnPpm = 1000.0
    private static let flammableDangerPpm = 5000.0
    private static let gasConfirmMs = 3000
    private static let gasClearMs = 5000
    private static let graceMs = 30_000
    private static let personConfirmMs = 5000
    private static let silenceMs = 300_000
    private static let calibrateMs = 2000
    private static let logCapacity = 16
    private static let cleanAirR0X100: UInt16 = 1034

    private(set) var alarm = AlarmType.none
    private(set) var personAlarm = false
    private var parked = false
    private var gas = GasLevel.ok
    private var gasEnabled = true
    private var radarEnabled = true
    private var placeHome = false
    private var autoParkOn = true
    private var needsCalibration = false

    private var reading = SimulatedReading()
    private var lastTickMs = 0
    private var parkedSinceMs = 0
    private var graceDone = false
    private var presenceHalfMs = 0
    private var gasUpSinceMs: [GasLevel: Int] = [:]
    private var gasDownSinceMs: Int?
    private var silencedAlarm = AlarmType.none
    private var silencedUntilMs = 0
    private var calibrationEndMs: Int?
    private var gasFaultLogged = false
    private var radarFaultLogged = false
    private var seq: UInt8 = 0
    private var events: [LogEvent] = []
    private let bootId: UInt16

    init(bootId: UInt16, parkedForSec: Int? = nil) {
        self.bootId = bootId
        log(.powerOn, nowMs: 0)
        if let parkedForSec { enterPark(nowMs: -parkedForSec * 1000) }
    }

    var log: EventLog { EventLog(version: ProtocolV1.version, bootId: bootId, events: events) }

    private var gasReady: Bool { gasEnabled && !reading.gasFault }
    private var present: Bool { radarEnabled && !reading.radarSilent && reading.present }

    // MARK: - Một nhịp, như engineTick

    mutating func tick(nowMs: Int, reading: SimulatedReading) {
        let dt = nowMs - lastTickMs
        lastTickMs = nowMs
        self.reading = reading

        logFaults(nowMs: nowMs)
        finishCalibration(nowMs: nowMs)
        gas = evaluateGas(nowMs: nowMs)
        updatePerson(nowMs: nowMs, dt: dt)

        let next = decideAlarm()
        if next != alarm { log(.alarmChanged, arg: next.rawValue, value: UInt16(clamping: Int(reading.coPpm)), nowMs: nowMs) }
        alarm = next
        if alarm == .none || silencedUntilMs <= nowMs { silencedAlarm = .none }
    }

    private func level(scaledBy k: Double) -> GasLevel {
        if reading.coPpm >= Self.coDangerPpm * k || reading.flammablePpm >= Self.flammableDangerPpm * k { return .danger }
        if reading.coPpm >= Self.coWarnPpm * k || reading.flammablePpm >= Self.flammableWarnPpm * k { return .warn }
        return .ok
    }

    /// Lên mức khi vượt ngưỡng liên tục 3 giây, xuống mức khi dưới ngưỡng có trễ 20% liên tục 5 giây.
    private mutating func evaluateGas(nowMs: Int) -> GasLevel {
        guard gasReady else {
            gasUpSinceMs.removeAll()
            gasDownSinceMs = nil
            return .ok
        }
        let up = level(scaledBy: 1)
        let down = level(scaledBy: 0.8)
        for l in [GasLevel.warn, .danger] {
            if up < l { gasUpSinceMs[l] = nil } else if gasUpSinceMs[l] == nil { gasUpSinceMs[l] = nowMs }
        }
        for l in [GasLevel.danger, .warn] where l > gas {
            if let since = gasUpSinceMs[l], nowMs - since >= Self.gasConfirmMs {
                gasDownSinceMs = nil
                return l
            }
        }
        guard down < gas else {
            gasDownSinceMs = nil
            return gas
        }
        let since = gasDownSinceMs ?? nowMs
        gasDownSinceMs = since
        guard nowMs - since >= Self.gasClearMs else { return gas }
        gasDownSinceMs = nil
        return down
    }

    private mutating func updatePerson(nowMs: Int, dt: Int) {
        // Khoảng dt của nhịp vừa hết thời gian chờ không được tính
        if parked && !graceDone {
            graceDone = nowMs - parkedSinceMs >= Self.graceMs
            presenceHalfMs = 0
            return
        }
        guard parked && radarEnabled else {
            presenceHalfMs = 0
            return
        }
        let full = Self.personConfirmMs * 2
        // Mất dấu thì giảm nửa tốc độ: trẻ ngủ có lúc radar không bắt được
        presenceHalfMs = present ? min(full, presenceHalfMs + dt * 2) : max(0, presenceHalfMs - dt)
        if presenceHalfMs >= full { personAlarm = true }
    }

    private func decideAlarm() -> AlarmType {
        let personAtRisk = placeHome ? present : personAlarm
        if personAtRisk && gas >= .warn { return .critical }
        if gas == .danger { return .gasDanger }
        if personAlarm { return .person }
        if gas == .warn { return .gasWarn }
        return .none
    }

    private mutating func logFaults(nowMs: Int) {
        if reading.gasFault && !gasFaultLogged {
            gasFaultLogged = true
            log(.sensorFault, arg: 0, nowMs: nowMs)
        }
        if reading.radarSilent && !radarFaultLogged {
            radarFaultLogged = true
            log(.sensorFault, arg: 1, nowMs: nowMs)
        }
    }

    private mutating func finishCalibration(nowMs: Int) {
        guard let end = calibrationEndMs, nowMs >= end else { return }
        calibrationEndMs = nil
        guard gasReady else {
            log(.calibrated, arg: 0, nowMs: nowMs)
            return
        }
        needsCalibration = false
        log(.calibrated, arg: 1, value: Self.cleanAirR0X100, nowMs: nowMs)
    }

    // MARK: - Lệnh, bảng lệnh trong docs/GIAO_THUC_BLE.md

    mutating func apply(_ command: DeviceCommand, nowMs: Int) {
        switch command {
        case .setParked(let on): setParked(on, nowMs: nowMs)
        case .acknowledge: acknowledge(nowMs: nowMs)
        case .setGasSensor(let on):
            guard gasEnabled != on else { return }
            gasEnabled = on
            log(.sensorToggled, arg: 0, value: on ? 1 : 0, nowMs: nowMs)
        case .setRadar(let on):
            guard radarEnabled != on else { return }
            radarEnabled = on
            if !on {
                personAlarm = false
                presenceHalfMs = 0
            }
            log(.sensorToggled, arg: 1, value: on ? 1 : 0, nowMs: nowMs)
        case .calibrate:
            guard calibrationEndMs == nil else { return }
            if gasReady { calibrationEndMs = nowMs + Self.calibrateMs } else { log(.calibrated, arg: 0, nowMs: nowMs) }
        case .setPlace(let home):
            guard placeHome != home, !personAlarm else { return }
            placeHome = home
            if home { leavePark(nowMs: nowMs) }
        case .setAutoPark(let on):
            autoParkOn = on
        case .testOutputs:
            break   // chỉ còi và đèn trên mạch, không đổi trạng thái
        }
    }

    private mutating func setParked(_ on: Bool, nowMs: Int) {
        if on {
            guard !placeHome, !parked else { return }
            enterPark(nowMs: nowMs)
            log(.parkChanged, arg: 1, nowMs: nowMs)
        } else {
            guard !personAlarm else { return }   // báo "người" chỉ tắt bằng xác nhận
            leavePark(nowMs: nowMs)
        }
    }

    private mutating func acknowledge(nowMs: Int) {
        guard alarm != .none else { return }
        log(.acknowledged, arg: 1, value: UInt16(alarm.rawValue), nowMs: nowMs)
        if personAlarm {
            leavePark(nowMs: nowMs)   // có người lớn quay lại xe -> về chế độ đang lái
        } else {
            silencedAlarm = alarm
            silencedUntilMs = nowMs + Self.silenceMs
        }
    }

    private mutating func enterPark(nowMs: Int) {
        parked = true
        parkedSinceMs = nowMs
        graceDone = false
        presenceHalfMs = 0
    }

    private mutating func leavePark(nowMs: Int) {
        if parked { log(.parkChanged, arg: 0, nowMs: nowMs) }
        parked = false
        graceDone = false
        presenceHalfMs = 0
        personAlarm = false
    }

    private mutating func log(_ type: LogEventType, arg: UInt8 = 0, value: UInt16 = 0, nowMs: Int) {
        events.append(LogEvent(uptimeSec: UInt32(max(0, nowMs) / 1000), type: type.rawValue, arg: arg, value: value))
        if events.count > Self.logCapacity { events.removeFirst() }
    }

    // MARK: - Khung trạng thái

    /// Khung kế tiếp, `seq` tăng mỗi khung và quay vòng.
    mutating func nextFrame(nowMs: Int) -> DeviceStatus {
        defer { seq &+= 1 }
        let gasShown = gasReady
        // Đường cong MQ9 trong config.h đảo ngược, chỉ để hiện số có lý. Điện áp là số minh hoạ
        let ratio = gasShown ? pow(max(reading.coPpm, 1) / 599.65, 1 / -2.244) : 0
        let silenced = alarm != .none && !personAlarm && alarm <= silencedAlarm && silencedUntilMs > nowMs
        let graceLeft = parked && !graceDone ? max(0, Self.graceMs - (nowMs - parkedSinceMs)) : 0
        return DeviceStatus(
            version: ProtocolV1.version, seq: seq, alarm: alarm, gasLevel: gas,
            parked: parked, silenced: silenced, gasValid: gasShown, present: present,
            gasOn: gasEnabled, radarOn: radarEnabled, gasFault: reading.gasFault, radarSilent: reading.radarSilent,
            placeHome: placeHome, autoParkOn: autoParkOn, needsCalibration: needsCalibration,
            personAlarm: personAlarm, autoParked: false, calibrating: calibrationEndMs != nil,
            coPpm: gasShown ? UInt16(clamping: Int(reading.coPpm)) : 0,
            flammablePpm: gasShown ? UInt16(clamping: Int(reading.flammablePpm)) : 0,
            distanceCm: present ? Int16(clamping: reading.distanceCm) : -1,
            ratioX100: UInt16(clamping: Int(ratio * 100)),
            warmupSec: 0,
            graceSec: UInt16(clamping: (graceLeft + 999) / 1000),
            voltMv: gasShown ? UInt16(clamping: 700 + Int(reading.coPpm) * 5) : 0,
            uptimeSec: UInt32(max(0, nowMs) / 1000))
    }
}
