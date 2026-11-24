import CoreLocation

/// Bản thật: chỉ xin quyền "Khi dùng app"; chạy nền bằng `CLBackgroundActivitySession` lúc đang nối thiết bị.
final class CoreLocationSource: NSObject, LocationSource, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<GeoPoint?, Never>] = []
    private var session: CLBackgroundActivitySession?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Gọi lúc người dùng bật Báo người thân.
    func requestPermission() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    func setBackgroundTracking(_ on: Bool) {
        if on {
            if session == nil { session = CLBackgroundActivitySession() }
        } else {
            session?.invalidate()
            session = nil
        }
    }

    func currentLocation() async -> GeoPoint? {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default: return nil
        }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            manager.requestLocation()
        }
    }

    private func finish(_ point: GeoPoint?) {
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume(returning: point) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last.map { GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) })
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(nil) }
}
