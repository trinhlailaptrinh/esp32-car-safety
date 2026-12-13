import Foundation

nonisolated struct GeoPoint: Codable, Equatable, Sendable {
    var latitude: Double
    var longitude: Double
}

/// Nguồn vị trí trừu tượng: bản thật dùng CoreLocation, test dùng bản giả.
protocol LocationSource: AnyObject, Sendable {
    /// Trả về nil khi chưa được cấp quyền hoặc không định vị được. Có thể chờ lâu: người gọi tự đặt hạn.
    func currentLocation() async -> GeoPoint?
    /// Giữ app chạy nền khi đang nối thiết bị, chỉ cần quyền "Khi dùng app".
    func setBackgroundTracking(_ on: Bool)
    /// Xin quyền "Khi dùng app" nếu chưa hỏi lần nào.
    func requestPermission()
}

/// Vị trí đỗ xe đã ghi, kèm giờ ghi.
nonisolated struct ParkedLocation: Codable, Equatable, Sendable {
    var point: GeoPoint
    var recordedAt: Date
}

/// Kết quả khi cần gửi tin.
nonisolated enum ResolvedLocation: Equatable, Sendable {
    case current(GeoPoint)
    /// Không lấy được vị trí hiện tại: dùng nơi đỗ xe, tin phải nói rõ giờ ghi.
    case parked(ParkedLocation)
    case unknown
}

/// Chỉ giữ một vị trí đỗ xe gần nhất, trên máy này.
nonisolated struct ParkingLocationStore {
    static let storageKey = "parkingLocation"
    nonisolated(unsafe) private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    var latest: ParkedLocation? {
        guard let data = defaults.data(forKey: Self.storageKey) else { return nil }
        return try? JSONDecoder().decode(ParkedLocation.self, from: data)
    }

    func save(_ location: ParkedLocation) {
        guard let data = try? JSONEncoder().encode(location) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    func clear() { defaults.removeObject(forKey: Self.storageKey) }
}

/// Ghi vị trí đỗ xe (SPEC mục 11) và chọn vị trí khi gửi tin (mục 20).
@MainActor
final class ParkingLocator {
    static let timeout: Duration = .seconds(10)
    /// Bật ở màn Người thân (Báo người thân).
    static let enabledKey = "relativeAlertEnabled"

    private let source: any LocationSource
    private let store: ParkingLocationStore
    private let isEnabled: () -> Bool
    private let now: () -> Date
    private let sleep: @Sendable (Duration) async -> Void

    init(source: any LocationSource, store: ParkingLocationStore,
         isEnabled: @escaping () -> Bool,
         now: @escaping () -> Date = { .now },
         sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.source = source
        self.store = store
        self.isEnabled = isEnabled
        self.now = now
        self.sleep = sleep
    }

    var parked: ParkedLocation? { store.latest }

    /// Gọi khi bật Báo người thân (và lúc mở app nếu đang bật): thiếu quyền thì tin báo không có vị trí.
    func requestPermission() { source.requestPermission() }

    /// Đang nối thiết bị thì cho app chạy nền để còn lấy vị trí khi báo động tới.
    func linkChanged(connected: Bool) {
        source.setBackgroundTracking(connected && isEnabled())
    }

    /// Gọi khi mất kết nối không do người bấm ngắt. Chỉ ghi khi đã bật tính năng và nơi lắp là xe.
    func recordParking(lastStatus: DeviceStatus?) async {
        guard isEnabled(), let lastStatus, !lastStatus.placeHome else { return }
        guard let point = await currentPoint() else { return }  // Không định vị được thì giữ vị trí cũ
        store.save(ParkedLocation(point: point, recordedAt: now()))
    }

    /// Vị trí hiện tại nếu về trong 10 giây; không thì nơi đỗ xe; không có cả hai thì `.unknown`.
    func resolve() async -> ResolvedLocation {
        if let point = await currentPoint() { return .current(point) }
        if let parked = store.latest { return .parked(parked) }
        return .unknown
    }

    private func currentPoint() async -> GeoPoint? {
        let source = source
        let sleep = sleep
        // Hai bên chạy đua, bên nào xong trước thì thắng; bên còn lại bị huỷ
        let (results, finish) = AsyncStream<GeoPoint?>.makeStream()
        let fetch = Task { finish.yield(await source.currentLocation()) }
        let timer = Task { await sleep(Self.timeout); finish.yield(nil) }
        var iterator = results.makeAsyncIterator()
        let first = await iterator.next() ?? nil
        fetch.cancel()
        timer.cancel()
        finish.finish()
        return first
    }
}
