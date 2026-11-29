@testable import ChargeCore
import XCTest

final class HealthHistoryTests: XCTestCase {
    var dir: URL!
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func sample(_ p: Int, temp: Double = 30, plugged: Bool = true, charging: Bool = false, mah: Int = 4400) -> HealthRecorder.Sample {
        .init(percent: p, temperatureC: temp, plugged: plugged, charging: charging, cycleCount: 35,
              nominalCapacity: mah, designCapacity: 4629, maxCapacityPercent: 99)
    }
    func t(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testAccumulatesAndIgnoresGaps() {
        let r = HealthRecorder(directory: dir, calendar: cal)
        r.record(sample(95, temp: 36), at: t("2026-11-29T10:00:00Z"))
        r.record(sample(95, temp: 36), at: t("2026-11-29T10:01:00Z"))   // +60s above 90, hot
        r.record(sample(85, temp: 30), at: t("2026-11-29T10:02:00Z"))   // +60s above 80 only
        r.record(sample(85), at: t("2026-11-29T12:00:00Z"))             // 2h gap (sleep): not counted
        let d = r.today!
        XCTAssertEqual(d.tracked, 120)
        XCTAssertEqual(d.above90, 60)
        XCTAssertEqual(d.above80, 120)
        XCTAssertEqual(d.hot, 60)
        XCTAssertEqual(d.averageCharge!, 90, accuracy: 0.01)
        XCTAssertEqual(d.maxTemp, 36)
        XCTAssertEqual(d.capacityPercent, 99)                       // macOS figure wins
        var raw = d; raw.maxCapacityPercent = nil
        XCTAssertEqual(raw.capacityPercent!, 4400.0 * 100 / 4629, accuracy: 0.001)   // mAh fallback
    }

    func testDayRolloverPersistsAndLoads() {
        let r = HealthRecorder(directory: dir, calendar: cal)
        r.record(sample(70), at: t("2026-11-28T23:59:00Z"))
        r.record(sample(70), at: t("2026-11-28T23:59:30Z"))
        r.record(sample(71), at: t("2026-11-29T00:00:10Z"))   // new day
        r.record(sample(72), at: t("2026-11-29T00:01:10Z"))
        r.saveToday()
        let days = HealthHistory.load(from: dir)
        XCTAssertEqual(days.map(\.date), ["2026-11-28", "2026-11-29"])
        XCTAssertEqual(days[0].tracked, 30)
        XCTAssertEqual(days[1].tracked, 60)
        // A restarted recorder resumes today's totals.
        XCTAssertEqual(HealthRecorder(directory: dir, calendar: cal).today?.tracked, 60)
    }

    func testProjection() {
        func day(_ i: Int, _ pct: Double) -> DailyHealth {
            var d = DailyHealth(date: DailyHealth.formatter.string(from: Date(timeIntervalSince1970: Double(i) * 86400 + 43200)))
            d.nominalCapacity = Int(pct * 10); d.designCapacity = 1000
            return d
        }
        // Too little data.
        XCTAssertNil(HealthHistory.projection((0..<20).map { day($0, 95) }))
        // Losing 0.01%/day = 3.65%/year from 95% -> about 4.1 years to 80%.
        let declining = (0..<60).map { day($0, 95 - Double($0) * 0.01) }
        let p = HealthHistory.projection(declining)!
        XCTAssertEqual(p.percentPerYear, -3.65, accuracy: 0.4)
        XCTAssertEqual(p.yearsUntil80!, (94.41 - 80) / 3.65, accuracy: 0.6)
        // Flat: no "years until 80".
        XCTAssertNil(HealthHistory.projection((0..<60).map { day($0, 95) })?.yearsUntil80)
    }
}
