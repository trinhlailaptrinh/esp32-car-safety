import XCTest
@testable import App

/// Màn Nguyên lý: công thức MQ9, giới hạn nói thẳng, số trực tiếp từ DeviceLink.
final class PrincipleContentTests: XCTestCase {
    // MARK: - Công thức

    func testCoCurveUsesDatasheetConstants() {
        XCTAssertEqual(GasCurve.co.a, 599.65)
        XCTAssertEqual(GasCurve.co.b, -2.244)
    }

    func testCoFormulaRecomputesPpmFromSampleRatios() throws {
        // Rs/R0 = 1 thì ppm đúng bằng A
        XCTAssertEqual(try XCTUnwrap(GasCurve.co.ppm(ratio: 1)), 599.65, accuracy: 0.001)
        // 599,65 × 2^−2,244 ≈ 126,6
        XCTAssertEqual(try XCTUnwrap(GasCurve.co.ppm(ratio: 2)), 599.65 * pow(2, -2.244), accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(GasCurve.co.ppm(ratio: 2)), 126.6, accuracy: 0.1)
        // Không khí sạch (Rs/R0 ≈ 9,6 theo datasheet) cho số rất nhỏ
        XCTAssertEqual(try XCTUnwrap(GasCurve.co.ppm(ratio: 9.6)), 3.75, accuracy: 0.01)
    }

    func testLowerRsMeansMoreGas() throws {
        let clean = try XCTUnwrap(GasCurve.co.ppm(ratio: 3))
        let dirty = try XCTUnwrap(GasCurve.co.ppm(ratio: 1.2))
        XCTAssertGreaterThan(dirty, clean)
    }

    func testInvalidRatioGivesNoNumber() {
        XCTAssertNil(GasCurve.co.ppm(ratio: 0))
        XCTAssertNil(GasCurve.co.ppm(ratio: -1))
        XCTAssertNil(GasCurve.co.ppm(ratio: .nan))
        XCTAssertNil(GasCurve.co.ppm(ratio: .infinity))
    }

    func testLiveFrameShowsRatioAndRecomputedCo() {
        var s = DeviceStatus.sample()
        s.ratioX100 = 200
        s.coPpm = 127
        s.flammablePpm = 300
        let live = PrincipleLive(status: s, connection: .connected)
        XCTAssertEqual(live.state, .live(gas: .reading(ratio: 2, co: 127, flammable: 300, recomputedCo: 127),
                                         person: "Không", distance: nil))
    }

    func testZeroRatioHasNoRecomputedNumber() {
        let live = PrincipleLive(status: .sample(), connection: .connected)
        guard case .live(.reading(_, _, _, let recomputed), _, _) = live.state else { return XCTFail("\(live)") }
        XCTAssertNil(recomputed)
    }

    // MARK: - Giới hạn

    func testLimitsSayAllFourPointsPlainly() {
        let limits = PrincipleContent.limits
        XCTAssertEqual(limits.count, 4)
        XCTAssertTrue(limits.contains { $0.contains("ppm") && $0.contains("ước lượng") })
        XCTAssertTrue(limits.contains { $0.contains("Không thay thế thiết bị báo CO đạt chuẩn") })
        XCTAssertTrue(limits.contains { $0.contains("Bluetooth") && $0.contains("còi") && $0.contains("lớp báo động cuối") })
        XCTAssertTrue(limits.contains { $0.contains("tắt máy") && $0.contains("ổ châm thuốc") })
    }

    func testAlgorithmMatchesFirmware() {
        XCTAssertEqual(PrincipleContent.graceSec, 30)
        XCTAssertEqual(PrincipleContent.personConfirmSec, 5)
        XCTAssertEqual(PrincipleContent.hysteresisPercent, 20)
        XCTAssertEqual(PrincipleContent.steps.map(\.value), [30, 5, 3, 5])
    }

    // MARK: - Trạng thái kết nối

    func testDisconnectedSaysSoAndOffersRetry() {
        let live = PrincipleLive(status: .sample(), connection: .disconnected("x"))
        guard case .unavailable(let badge, _, let detail, let canRetry) = live.state else { return XCTFail("\(live)") }
        XCTAssertEqual(badge, "Mất kết nối")
        XCTAssertTrue(detail.contains("Không có số đo trực tiếp"))
        XCTAssertTrue(canRetry)
    }

    func testConnectedWithoutFrameIsConnecting() {
        guard case .unavailable(let badge, _, _, false) = PrincipleLive(status: nil, connection: .connected).state
        else { return XCTFail() }
        XCTAssertEqual(badge, "Đang nối")
    }

    func testSensorStatesNeverShowStaleNumbers() {
        var s = DeviceStatus.sample()
        s.gasOn = false
        s.radarOn = false
        XCTAssertEqual(PrincipleLive(status: s, connection: .connected).state,
                       .live(gas: .unavailable("Cảm biến khí đang tắt."), person: "Tắt", distance: nil))
        s = .sample(present: true)
        s.warmupSec = 40
        s.distanceCm = 150
        XCTAssertEqual(PrincipleLive(status: s, connection: .connected).state,
                       .live(gas: .unavailable("Đang làm nóng, còn 40 giây."), person: "Có", distance: "1,5 m"))
    }

    // MARK: - Với bản Mô phỏng (-mockDevice) số đổi theo kịch bản

    @MainActor
    func testSimulatedGasRisingChangesLiveNumbers() throws {
        let link = SimulatedLink(scenario: .gasRising, sleeper: nil)
        link.start()
        let first = PrincipleLive(status: link.latestStatus, connection: link.connection)
        link.advance(seconds: 20)
        let later = PrincipleLive(status: link.latestStatus, connection: link.connection)
        guard case .live(.reading(let r1, let co1, let gas1, let re1), _, _) = first.state,
              case .live(.reading(let r2, let co2, let gas2, let re2), _, _) = later.state
        else { return XCTFail("\(first) \(later)") }
        XCTAssertGreaterThan(co2, co1)
        XCTAssertGreaterThan(gas2, gas1)
        XCTAssertLessThan(r2, r1, "khí tăng thì Rs/R0 giảm")
        // Số tính lại từ Rs/R0 khớp số mạch gửi (sai lệch do làm tròn Rs/R0 hai chữ số)
        let recomputed = try XCTUnwrap(re2)
        XCTAssertEqual(Double(recomputed), Double(co2), accuracy: Double(co2) * 0.03)
        XCTAssertNotNil(re1)
    }

    @MainActor
    func testSimulatedPersonAndDisconnectScenarios() {
        let person = SimulatedLink(scenario: .forgottenPerson, sleeper: nil)
        person.start()
        XCTAssertEqual(PrincipleLive(status: person.latestStatus, connection: person.connection).state,
                       .live(gas: .reading(ratio: person.latestStatus?.ratio ?? 0, co: 9, flammable: 64,
                                           recomputedCo: GasCurve.co.ppm(ratio: person.latestStatus?.ratio ?? 0)
                                               .map { Int($0.rounded()) }),
                             person: "Có", distance: "85 cm"))

        let lost = SimulatedLink(scenario: .disconnected, sleeper: nil)
        lost.start()
        lost.advance(seconds: 6)
        guard case .unavailable(let badge, _, _, _) = PrincipleLive(status: lost.latestStatus,
                                                                    connection: lost.connection).state
        else { return XCTFail() }
        XCTAssertEqual(badge, "Mất kết nối")
    }
}
