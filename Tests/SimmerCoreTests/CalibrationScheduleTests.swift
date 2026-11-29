@testable import SimmerCore
import XCTest

final class CalibrationTests: XCTestCase {
    func testFullRun() {
        var c = HelperConfig(); c.calibrationRequest = "A"; c.calibrationHoldMinutes = 60; c.calibrationDischargeTo = 15
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var s = CalibrationState.advance(nil, config: c, percent: 70, pluggedIn: true, now: t0)
        XCTAssertEqual(s?.phase, .charging)
        s = CalibrationState.advance(s, config: c, percent: 99, pluggedIn: true, now: t0 + 3000)
        XCTAssertEqual(s?.phase, .charging)
        s = CalibrationState.advance(s, config: c, percent: 100, pluggedIn: true, now: t0 + 3600)
        XCTAssertEqual(s?.phase, .holding)
        s = CalibrationState.advance(s, config: c, percent: 100, pluggedIn: true, now: t0 + 3600 + 3599)
        XCTAssertEqual(s?.phase, .holding)
        s = CalibrationState.advance(s, config: c, percent: 100, pluggedIn: true, now: t0 + 7200)
        XCTAssertEqual(s?.phase, .discharging)
        s = CalibrationState.advance(s, config: c, percent: 16, pluggedIn: true, now: t0 + 20000)
        XCTAssertEqual(s?.phase, .discharging)
        s = CalibrationState.advance(s, config: c, percent: 15, pluggedIn: true, now: t0 + 21000)
        XCTAssertEqual(s?.phase, .done)
        s = CalibrationState.advance(s, config: c, percent: 40, pluggedIn: true, now: t0 + 30000)
        XCTAssertEqual(s?.phase, .done)     // stays done until a new request
    }

    func testUnplugRestartsHoldTimerAndNewRequestRestarts() {
        var c = HelperConfig(); c.calibrationRequest = "A"
        let t0 = Date(timeIntervalSince1970: 0)
        var s: CalibrationState? = CalibrationState(requestID: "A", phase: .holding, phaseStarted: t0, started: t0)
        s = CalibrationState.advance(s, config: c, percent: 100, pluggedIn: false, now: t0 + 3000)
        XCTAssertEqual(s?.phaseStarted, t0 + 3000)
        c.calibrationRequest = "B"
        XCTAssertEqual(CalibrationState.advance(s, config: c, percent: 50, pluggedIn: true)?.phase, .charging)
        c.calibrationRequest = nil
        XCTAssertNil(CalibrationState.advance(s, config: c, percent: 50, pluggedIn: true))
    }

    func testPolicyDuringCalibration() {
        var p = ChargePolicy()
        var c = HelperConfig(); c.limit = 60   // would normally sail at 60
        let charging = p.decide(c, .init(percent: 70, pluggedIn: true, calibration: .charging))
        XCTAssertFalse(charging.adapterOff); XCTAssertEqual(charging.reason, .calibratingCharge); XCTAssertTrue(charging.keepAwake)
        XCTAssertEqual(p.decide(c, .init(percent: 50, pluggedIn: true, calibration: .discharging)).adapterOff, true)
        XCTAssertFalse(p.decide(c, .init(percent: 9, pluggedIn: true, calibration: .discharging)).adapterOff)   // safety floor
        c.heatProtection = true
        XCTAssertEqual(p.decide(c, .init(percent: 90, pluggedIn: true, temperatureC: 40, calibration: .charging)).reason, .hot)
        XCTAssertEqual(p.decide(HelperConfig(), .init(percent: 90, pluggedIn: true, calibration: .done)).reason, nil)
    }
}

final class ScheduleTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }   // UTC

    func testLastOccurrence() {
        var r = ScheduleRule(); r.weekdays = [6]; r.hour = 8; r.minute = 0     // Fridays 08:00
        // 2026-11-27 is a Friday.
        XCTAssertEqual(r.lastOccurrence(onOrBefore: date("2026-11-27T09:00:00Z"), calendar: cal), date("2026-11-27T08:00:00Z"))
        XCTAssertEqual(r.lastOccurrence(onOrBefore: date("2026-11-27T07:59:00Z"), calendar: cal), date("2026-11-20T08:00:00Z"))
        XCTAssertEqual(r.lastOccurrence(onOrBefore: date("2026-11-29T12:00:00Z"), calendar: cal), date("2026-11-27T08:00:00Z"))
    }

    func testIsDueWithGraceAndLastFired() {
        var r = ScheduleRule(); r.weekdays = [6]; r.hour = 8
        let fri0805 = date("2026-11-27T08:05:00Z")
        XCTAssertTrue(r.isDue(now: fri0805, lastFired: date("2026-11-26T00:00:00Z"), calendar: cal))
        XCTAssertFalse(r.isDue(now: fri0805, lastFired: date("2026-11-27T08:01:00Z"), calendar: cal))   // already fired
        XCTAssertFalse(r.isDue(now: date("2026-11-27T15:00:00Z"), lastFired: .distantPast, calendar: cal)) // > 6h late
        r.enabled = false
        XCTAssertFalse(r.isDue(now: fri0805, lastFired: .distantPast, calendar: cal))
    }

    func testDescriptions() {
        var r = ScheduleRule()
        XCTAssertEqual(r.daysDescription, "Weekdays")
        r.weekdays = Set(1...7); XCTAssertEqual(r.daysDescription, "Every day")
        r.action = .setLimit; r.limit = 60; XCTAssertEqual(r.actionDescription, "Set limit to 60%")
    }
}
