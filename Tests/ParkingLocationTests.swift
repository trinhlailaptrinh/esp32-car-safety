import XCTest
@testable import App

@MainActor
final class FakeLocationSource: LocationSource {
    /// nil và `hangs == false`: không định vị được ngay. `hangs`: không bao giờ về.
    var point: GeoPoint?
    var hangs = false
    private(set) var background: [Bool] = []
    private(set) var permissionRequests = 0

    func requestPermission() { permissionRequests += 1 }

    func currentLocation() async -> GeoPoint? {
        if hangs { try? await Task.sleep(for: .seconds(3600)); return nil }
        return point
    }

    func setBackgroundTracking(_ on: Bool) { background.append(on) }
}

@MainActor
final class ParkingLocationTests: XCTestCase {
    private var defaults: UserDefaults!
    private var source: FakeLocationSource!
    private var enabled = true
    private var clock = Date(timeIntervalSince1970: 1_000)
    private let hcm = GeoPoint(latitude: 10.77, longitude: 106.70)
    private let hanoi = GeoPoint(latitude: 21.03, longitude: 105.85)

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "ParkingLocationTests-\(UUID().uuidString)")
        source = FakeLocationSource()
        enabled = true
    }

    private func makeLocator() -> ParkingLocator {
        let source = source!
        // Hạn 10 giây chỉ trôi qua (tức thì) khi nguồn vị trí treo; còn lại chờ mãi để không đua với kết quả
        return ParkingLocator(source: source, store: ParkingLocationStore(defaults: defaults),
                       isEnabled: { [unowned self] in enabled }, now: { [unowned self] in clock },
                       sleep: { _ in
                           if await source.hangs { return }
                           try? await Task.sleep(for: .seconds(3600))
                       })
    }

    func testRequestPermissionReachesLocationSource() {
        let locator = makeLocator()
        XCTAssertEqual(source.permissionRequests, 0)
        locator.requestPermission()
        XCTAssertEqual(source.permissionRequests, 1)
    }

    func testRecordsParkingWhenEnabledAndInCar() async {
        source.point = hcm
        let locator = makeLocator()
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        XCTAssertEqual(locator.parked, ParkedLocation(point: hcm, recordedAt: clock))
    }

    func testDoesNotRecordWhenFeatureOff() async {
        source.point = hcm
        enabled = false
        let locator = makeLocator()
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        XCTAssertNil(locator.parked)
    }

    func testDoesNotRecordAtHomeOrWithoutStatus() async {
        source.point = hcm
        let locator = makeLocator()
        await locator.recordParking(lastStatus: .sample(placeHome: true))
        await locator.recordParking(lastStatus: nil)
        XCTAssertNil(locator.parked)
    }

    func testLaterRecordReplacesEarlierOne() async {
        let locator = makeLocator()
        source.point = hcm
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        clock = Date(timeIntervalSince1970: 2_000)
        source.point = hanoi
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        XCTAssertEqual(locator.parked, ParkedLocation(point: hanoi, recordedAt: clock))
    }

    func testFailedLocationKeepsPreviousRecord() async {
        let locator = makeLocator()
        source.point = hcm
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        source.point = nil
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        XCTAssertEqual(locator.parked?.point, hcm)
    }

    func testRecordSurvivesRelaunch() async {
        source.point = hcm
        await makeLocator().recordParking(lastStatus: .sample(placeHome: false))
        XCTAssertEqual(makeLocator().parked?.point, hcm)
    }

    func testResolveUsesCurrentLocationWhenAvailable() async {
        let locator = makeLocator()
        source.point = hcm
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        source.point = hanoi
        let result = await locator.resolve()
        XCTAssertEqual(result, .current(hanoi))
    }

    func testResolveFallsBackToParkedWithRecordTimeWhenNoFixIn10Seconds() async {
        let locator = makeLocator()
        source.point = hcm
        await locator.recordParking(lastStatus: .sample(placeHome: false))
        source.hangs = true
        let result = await locator.resolve()
        XCTAssertEqual(result, .parked(ParkedLocation(point: hcm, recordedAt: clock)))
    }

    func testResolveIsUnknownWithNeitherLocation() async {
        source.hangs = true
        let result = await makeLocator().resolve()
        XCTAssertEqual(result, .unknown)
    }

    func testBackgroundTrackingOnlyWhileConnectedAndEnabled() {
        let locator = makeLocator()
        locator.linkChanged(connected: true)
        enabled = false
        locator.linkChanged(connected: true)
        locator.linkChanged(connected: false)
        XCTAssertEqual(source.background, [true, false, false])
    }

    func testInfoPlistAsksWhenInUseOnly() throws {
        let info = try XCTUnwrap(Bundle(for: VehicleMonitor.self).infoDictionary)
        let reason = try XCTUnwrap(info["NSLocationWhenInUseUsageDescription"] as? String)
        XCTAssertFalse(reason.isEmpty)
        XCTAssertNil(info["NSLocationAlwaysAndWhenInUseUsageDescription"])
        XCTAssertNil(info["NSLocationAlwaysUsageDescription"])
        XCTAssertEqual(info["UIBackgroundModes"] as? [String], ["bluetooth-central"])
    }
}
