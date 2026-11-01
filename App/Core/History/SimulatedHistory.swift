import Foundation

/// Lịch sử mẫu của bản Mô phỏng, chỉ nạp vào nguồn mô phỏng. Tính được hoàn toàn từ `now` nên test và ảnh chụp ổn định.
nonisolated enum SimulatedHistory {
    struct Event: Equatable, Sendable {
        let at: Date
        let type: LogEventType
        let arg: Int
        let value: Int
    }

    /// Thưa hơn 10 giây để nạp nhanh; vẫn dưới `HistoryChartData.minGapSeconds` nên đường vẽ liền.
    static let spacing: TimeInterval = 180
    private static let week = HistoryRange.week.seconds
    /// Một lần thiết bị nghỉ tám tiếng, để biểu đồ có khoảng không có mẫu.
    private static let quietHours = (start: 16.0, end: 8.0)
    private static let peakHoursAgo = 3.0

    static func samples(for scenario: SimulatedScenario, now: Date) -> [HistoryPoint] {
        let peak = peakReading(of: scenario)
        var result: [HistoryPoint] = []
        var age = week - spacing
        while age >= 0 {
            let hours = age / 3600
            if hours > quietHours.end, hours < quietHours.start {
                age -= spacing
                continue
            }
            // Dao động êm theo ngày, cộng một đợt khí dâng lên rồi tan quanh đỉnh
            let daily = (1 + sin(age / 13_751)) / 2
            let bump = max(0, 1 - abs(hours - peakHoursAgo) / 0.75)
            let co = 6 + 5 * daily + (peak.coPpm - 11) * bump
            let flammable = 50 + 30 * daily + (peak.flammablePpm - 80) * bump
            result.append(HistoryPoint(at: now.addingTimeInterval(-age), coPpm: Int(max(0, co)),
                                       flammablePpm: Int(max(0, flammable))))
            age -= spacing
        }
        return result
    }

    static func events(for scenario: SimulatedScenario, now: Date) -> [Event] {
        let peak = peakReading(of: scenario)
        let hoursAgo = { (hours: Double) in now.addingTimeInterval(-hours * 3600) }
        var result = [
            Event(at: hoursAgo(26), type: .powerOn, arg: 0, value: 0),
            Event(at: hoursAgo(25.9), type: .parkChanged, arg: 1, value: 0),
            Event(at: hoursAgo(5), type: .parkChanged, arg: 0, value: 0),
        ]
        if peak.coPpm >= GaugeScale.co.warn {
            result.append(Event(at: hoursAgo(peakHoursAgo + 0.3), type: .alarmChanged,
                                arg: Int(AlarmType.gasWarn.rawValue), value: Int(GaugeScale.co.warn) + 2))
            result.append(Event(at: hoursAgo(peakHoursAgo - 0.5), type: .alarmChanged, arg: 0, value: 9))
        }
        return result
    }

    private static func peakReading(of scenario: SimulatedScenario) -> SimulatedReading {
        (0...600).lazy.map { scenario.reading(atSec: $0, personLeft: false) }
            .max { $0.coPpm < $1.coPpm } ?? SimulatedReading()
    }
}
