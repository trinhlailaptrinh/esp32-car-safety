import CoreGraphics
import XCTest
@testable import App

/// Thang đoạn 60/30/10 của mặt đồng hồ: 0 tới cảnh báo, cảnh báo tới nguy hiểm, trên nguy hiểm.
final class GaugeScaleTests: XCTestCase {
    func testZeroPpmSitsAtTheBottomOfTheScale() {
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 0), 0)
        XCTAssertEqual(GaugeScale.flammable.fraction(ppm: 0), 0)
    }

    func testWarnThresholdIsAtSixtyPercent() {
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 50), 0.6, accuracy: 1e-9)
        XCTAssertEqual(GaugeScale.flammable.fraction(ppm: 1000), 0.6, accuracy: 1e-9)
    }

    func testDangerThresholdIsAtNinetyPercent() {
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 200), 0.9, accuracy: 1e-9)
        XCTAssertEqual(GaugeScale.flammable.fraction(ppm: 5000), 0.9, accuracy: 1e-9)
    }

    func testFarAboveDangerClampsAtTheTop() {
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 400), 1, accuracy: 1e-9)
        XCTAssertEqual(GaugeScale.co.fraction(ppm: Double(UInt16.max)), 1)
        XCTAssertEqual(GaugeScale.flammable.fraction(ppm: Double(UInt16.max)), 1)
    }

    func testEachSegmentIsLinearOnItsOwn() {
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 25), 0.3, accuracy: 1e-9)
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 125), 0.75, accuracy: 1e-9)
        XCTAssertEqual(GaugeScale.co.fraction(ppm: 300), 0.95, accuracy: 1e-9)
    }

    func testBadInputStaysAtTheBottom() {
        XCTAssertEqual(GaugeScale.co.fraction(ppm: -5), 0)
        XCTAssertEqual(GaugeScale.co.fraction(ppm: .nan), 0)
    }

    func testFractionNeverGoesBackDownAsPpmRises() {
        var last = -1.0
        for ppm in stride(from: 0.0, through: 6000, by: 7) {
            let f = GaugeScale.flammable.fraction(ppm: ppm)
            XCTAssertGreaterThanOrEqual(f, last)
            last = f
        }
    }

    func testBothArcsRunFromBottomToTopAndMirrorEachOther() {
        XCTAssertEqual(GaugeArc.left.clockDegrees(fraction: 0), 210, accuracy: 1e-9)   // 7 giờ
        XCTAssertEqual(GaugeArc.left.clockDegrees(fraction: 1), 330, accuracy: 1e-9)   // 11 giờ
        XCTAssertEqual(GaugeArc.right.clockDegrees(fraction: 0), 150, accuracy: 1e-9)  // 5 giờ
        XCTAssertEqual(GaugeArc.right.clockDegrees(fraction: 1), 30, accuracy: 1e-9)   // 1 giờ
        XCTAssertEqual(GaugeArc.left.clockDegrees(fraction: 0.6) + GaugeArc.right.clockDegrees(fraction: 0.6), 360,
                       accuracy: 1e-9)
    }

    func testWarnMarksOfBothGasesShareOneHorizon() {
        let center = CGPoint(x: 100, y: 100)
        let co = GaugeArc.left.point(fraction: GaugeScale.co.fraction(ppm: 50), center: center, radius: 90)
        let gas = GaugeArc.right.point(fraction: GaugeScale.flammable.fraction(ppm: 1000), center: center, radius: 90)
        XCTAssertEqual(co.y, gas.y, accuracy: 1e-6)
        XCTAssertLessThan(co.y, center.y, "vạch cảnh báo ở nửa trên, kim dưới đường là ổn")
        XCTAssertLessThan(co.x, center.x)
        XCTAssertGreaterThan(gas.x, center.x)
    }

    func testFortyTicksSplitEvenlyWithDoubleTicksInTheDangerZone() {
        XCTAssertEqual((GaugeTick.all.count - 1) * 2, 40, "hai mươi khoảng mỗi cung")
        XCTAssertEqual(GaugeTick.all.first?.fraction, 0)
        XCTAssertEqual(GaugeTick.all.last?.fraction, 1)
        XCTAssertEqual(GaugeTick.all.filter { $0.kind == .warn }.count, 1)
        XCTAssertEqual(GaugeTick.all.first { $0.kind == .warn }?.fraction ?? 0, 0.6, accuracy: 1e-9)
        for tick in GaugeTick.all where tick.kind == .danger {
            XCTAssertGreaterThanOrEqual(tick.fraction, 0.9 - 1e-9)
        }
        XCTAssertFalse(GaugeTick.all.filter { $0.kind == .danger }.isEmpty)
    }
}
