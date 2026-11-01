import Foundation

/// Ba khoảng xem của màn Lịch sử.
nonisolated enum HistoryRange: String, CaseIterable, Identifiable, Sendable {
    case hour, day, week

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hour: "1 giờ"
        case .day: "24 giờ"
        case .week: "7 ngày"
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: 86_400
        case .week: 604_800
        }
    }

    func start(now: Date) -> Date { now.addingTimeInterval(-seconds) }

    /// Khoảng gộp để biểu đồ không quá `maxPoints` điểm, chọn dư một chút để không vượt do lệch nhóm.
    var bucketSeconds: TimeInterval { seconds / Double(HistoryChartData.maxPoints - 2) }

    /// Khoảng càng dài thì càng ít cần đọc lại: 7 ngày có tới 60 nghìn mẫu, không đọc mỗi 10 giây.
    var refreshEveryWrites: Int {
        switch self {
        case .hour: 1
        case .day: 6
        case .week: 60
        }
    }

    /// Nhãn trục thời gian, cũ trước mới sau.
    var axisLabels: [String] {
        switch self {
        case .hour: ["-1 giờ", "-30 phút", "Bây giờ"]
        case .day: ["-24 giờ", "-12 giờ", "Bây giờ"]
        case .week: ["-7 ngày", "-3,5 ngày", "Bây giờ"]
        }
    }
}

/// Một mẫu đã đọc ra khỏi kho, hoặc một nhóm mẫu đã gộp.
nonisolated struct HistoryPoint: Equatable, Sendable {
    let at: Date
    let coPpm: Int
    let flammablePpm: Int

    /// Hai khí dùng chung thang 60/30/10 của mặt đồng hồ nên ngưỡng nằm cùng độ cao.
    var coFraction: Double { GaugeScale.co.fraction(ppm: Double(coPpm)) }
    var flammableFraction: Double { GaugeScale.flammable.fraction(ppm: Double(flammablePpm)) }
}

/// Khoảng không có mẫu trên biểu đồ.
nonisolated struct HistoryGap: Equatable, Sendable {
    let start: Date
    let end: Date
}

nonisolated struct HistoryPeak: Equatable, Sendable {
    let ppm: Int
    let at: Date
}

nonisolated enum HistoryChartData {
    static let maxPoints = 180
    /// Mất vài mẫu không phải khoảng trống; dưới mức này đường vẽ vẫn liền.
    static let minGapSeconds: TimeInterval = 300

    /// Giữ giá trị cao nhất của mỗi nhóm: gộp điểm mà làm mất đỉnh khí thì biểu đồ nói sai.
    static func condense(_ points: [HistoryPoint], range: HistoryRange) -> [HistoryPoint] {
        guard points.count > maxPoints else { return points }
        let bucket = range.bucketSeconds
        var result: [HistoryPoint] = []
        var currentBucket: Int?
        for point in points {
            let index = Int((point.at.timeIntervalSinceReferenceDate / bucket).rounded(.down))
            if index == currentBucket, let last = result.last {
                result[result.count - 1] = HistoryPoint(at: last.at, coPpm: max(last.coPpm, point.coPpm),
                                                        flammablePpm: max(last.flammablePpm, point.flammablePpm))
            } else {
                result.append(point)
                currentBucket = index
            }
        }
        return result
    }

    /// `points` đã xếp theo giờ. Tính cả đoạn từ mẫu cuối đến hiện tại, lúc thiết bị đang không nối.
    static func gaps(in points: [HistoryPoint], range: HistoryRange, now: Date) -> [HistoryGap] {
        let limit = max(minGapSeconds, range.bucketSeconds * 3)
        var result: [HistoryGap] = []
        for (before, after) in zip(points, points.dropFirst())
        where after.at.timeIntervalSince(before.at) > limit {
            result.append(HistoryGap(start: before.at, end: after.at))
        }
        if let last = points.last, now.timeIntervalSince(last.at) > limit {
            result.append(HistoryGap(start: last.at, end: now))
        }
        return result
    }

    /// Cắt đường vẽ tại các khoảng trống, để không nối liền qua lúc không có mẫu.
    static func segments(of points: [HistoryPoint], gaps: [HistoryGap]) -> [[HistoryPoint]] {
        var result: [[HistoryPoint]] = []
        var current: [HistoryPoint] = []
        for point in points {
            if let last = current.last, gaps.contains(where: { $0.start == last.at && $0.end == point.at }) {
                result.append(current)
                current = []
            }
            current.append(point)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

/// Mọi thứ màn Lịch sử cần cho một khoảng xem, tính xong trước khi tới View.
nonisolated struct HistorySnapshot: Equatable, Sendable {
    let range: HistoryRange
    let start: Date
    let end: Date
    let points: [HistoryPoint]
    let gaps: [HistoryGap]
    let peakCO: HistoryPeak?
    let peakFlammable: HistoryPeak?
    let events: [HistoryEntry]
    /// Toàn bộ kho của nguồn này không có gì. Chọn 1 giờ mà chỉ có dữ liệu cũ hơn thì không gọi là rỗng.
    let isEmpty: Bool

    var segments: [[HistoryPoint]] { HistoryChartData.segments(of: points, gaps: gaps) }

    /// VoiceOver đọc thay cho đường vẽ.
    var spokenSummary: String {
        guard let peakCO, let peakFlammable else { return "Chưa có mẫu trong \(range.title) qua." }
        return "Trong \(range.title) qua, CO cao nhất \(peakCO.ppm) ppm ước lượng lúc "
            + "\(HistoryEventText.clock(peakCO.at, now: end)), khí cháy cao nhất \(peakFlammable.ppm) ppm ước lượng lúc "
            + "\(HistoryEventText.clock(peakFlammable.at, now: end))."
    }

    static func make(samples: [HistoryPoint], events: [HistoryEntry], range: HistoryRange, now: Date,
                     hasOlderData: Bool = false) -> HistorySnapshot {
        let start = range.start(now: now)
        let visible = samples.filter { $0.at >= start }
        let condensed = HistoryChartData.condense(visible, range: range)
        return HistorySnapshot(
            range: range, start: start, end: now, points: condensed,
            gaps: HistoryChartData.gaps(in: condensed, range: range, now: now),
            peakCO: peak(of: visible, \.coPpm),
            peakFlammable: peak(of: visible, \.flammablePpm),
            events: events.filter { $0.at >= start },
            isEmpty: samples.isEmpty && events.isEmpty && !hasOlderData)
    }

    private static func peak(of points: [HistoryPoint], _ value: KeyPath<HistoryPoint, Int>) -> HistoryPeak? {
        // Lấy lần đầu đạt đỉnh: `max(by:)` trả phần tử cuối khi bằng nhau
        guard var best = points.first else { return nil }
        for point in points where point[keyPath: value] > best[keyPath: value] { best = point }
        return HistoryPeak(ppm: best[keyPath: value], at: best.at)
    }
}

nonisolated enum HistoryScreenState: Equatable, Sendable {
    case loading
    case empty
    case failed(String)
    case content

    /// Đã có dữ liệu thì lỗi chỉ là dòng báo trên màn, không che mất lịch sử.
    static func resolve(snapshot: HistorySnapshot?, reading: Bool, failure: String?) -> HistoryScreenState {
        if let snapshot, !snapshot.isEmpty { return .content }
        if let failure { return .failed(failure) }
        guard let snapshot, snapshot.isEmpty, !reading else { return .loading }
        return .empty
    }
}
