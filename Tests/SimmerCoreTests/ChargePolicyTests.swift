@testable import SimmerCore
import XCTest

final class ChargePolicyTests: XCTestCase {
    func cfg(_ f: (inout HelperConfig) -> Void = { _ in }) -> HelperConfig { var c = HelperConfig(); f(&c); return c }
    func input(_ p: Int, plugged: Bool = true, temp: Double? = 25, lid: Bool = false, sleeping: Bool = false) -> ChargePolicy.Input {
        .init(percent: p, pluggedIn: plugged, temperatureC: temp, lidClosed: lid, sleeping: sleeping)
    }

    func testNativeStepLimitNeedsNoAdapterControl() {
        var p = ChargePolicy()
        XCTAssertFalse(p.decide(cfg { $0.limit = 80 }, input(85)).adapterOff)
        XCTAssertFalse(p.decide(cfg { $0.limit = 80 }, input(60)).adapterOff)
    }

    func testSailingBelow80WithHysteresis() {
        var p = ChargePolicy()
        let c = cfg { $0.limit = 60; $0.sailingRange = 3 }
        XCTAssertFalse(p.decide(c, input(55)).adapterOff)           // charge up
        XCTAssertEqual(p.decide(c, input(60)).reason, .sailing)     // reached limit
        XCTAssertTrue(p.decide(c, input(58)).adapterOff)            // still drifting down
        XCTAssertFalse(p.decide(c, input(57)).adapterOff)           // bottom of band -> charge
        XCTAssertFalse(p.decide(c, input(59)).adapterOff)           // charging back up
        XCTAssertTrue(p.decide(c, input(60)).adapterOff)
    }

    func testOneShotDischargeClearsAtLimit() {
        var p = ChargePolicy()
        let c = cfg { $0.limit = 80; $0.dischargeNow = true }
        let d1 = p.decide(c, input(90))
        XCTAssertEqual(d1.reason, .discharging); XCTAssertTrue(d1.keepAwake)
        let d2 = p.decide(c, input(80))
        XCTAssertFalse(d2.adapterOff); XCTAssertTrue(d2.clearDischargeNow)
    }

    func testHeatProtectionHysteresis() {
        var p = ChargePolicy()
        let c = cfg { $0.heatProtection = true; $0.heatThresholdC = 35 }
        XCTAssertEqual(p.decide(c, input(50, temp: 36)).reason, .hot)
        XCTAssertTrue(p.decide(c, input(50, temp: 34)).adapterOff)
        XCTAssertFalse(p.decide(c, input(50, temp: 32.9)).adapterOff)
    }

    func testSafetyFloorAndTopUpAndUnplugged() {
        var p = ChargePolicy()
        XCTAssertFalse(p.decide(cfg { $0.limit = 60; $0.heatProtection = true }, input(9, temp: 45)).adapterOff)
        XCTAssertFalse(p.decide(cfg { $0.limit = 60; $0.topUp = true }, input(70)).adapterOff)
        XCTAssertTrue(p.decide(cfg { $0.limit = 60; $0.topUp = true }, input(100)).clearTopUp)
        XCTAssertFalse(p.decide(cfg { $0.autoDischarge = true }, input(95, plugged: false)).adapterOff)
    }

    func testClamshellBlocksDischargeUnlessAllowed() {
        var p = ChargePolicy()
        XCTAssertFalse(p.decide(cfg { $0.autoDischarge = true }, input(90, lid: true)).adapterOff)
        XCTAssertTrue(p.decide(cfg { $0.autoDischarge = true; $0.dischargeInClamshell = true }, input(90, lid: true)).adapterOff)
    }

    func testSleepLeavesAdapterOnUnlessStopCharging() {
        var p = ChargePolicy()
        XCTAssertFalse(p.decide(cfg { $0.limit = 60 }, input(60, sleeping: true)).adapterOff)
        XCTAssertEqual(p.decide(cfg { $0.stopChargingWhenSleeping = true }, input(50, sleeping: true)).reason, .sleeping)
    }

    func testConfigPartialDecodeUsesDefaults() {
        let c = HelperConfig.decodeMerged(#"{"limit": 5, "autoDischarge": true}"#.data(using: .utf8)!)
        XCTAssertEqual(c?.limit, 20)             // clamped
        XCTAssertEqual(c?.autoDischarge, true)
        XCTAssertEqual(c?.sailingRange, 3)       // default
        XCTAssertEqual(HelperConfig.nativeCeiling(for: 60), 80)
        XCTAssertEqual(HelperConfig.nativeCeiling(for: 82), 85)
        XCTAssertEqual(HelperConfig.nativeCeiling(for: 90), 90)
    }
}
