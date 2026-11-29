import Foundation

/// Decides whether to cut the power adapter (SMC CHIE). On firmware without a charge-inhibit key this is
/// the only way to stop charging below the native 80% floor: the Mac runs from battery until re-enabled.
public struct ChargePolicy: Sendable {
    public struct Input: Sendable {
        public var percent: Int
        public var pluggedIn: Bool
        public var temperatureC: Double?
        public var lidClosed = false
        public var sleeping = false
        public init(percent: Int, pluggedIn: Bool, temperatureC: Double? = nil, lidClosed: Bool = false, sleeping: Bool = false) {
            self.percent = percent; self.pluggedIn = pluggedIn; self.temperatureC = temperatureC
            self.lidClosed = lidClosed; self.sleeping = sleeping
        }
    }

    public enum Reason: String, Codable, Sendable {
        case hot = "Paused: battery is hot"
        case sleeping = "Paused while sleeping"
        case discharging = "Discharging to limit"
        case sailing = "Sailing near limit"
    }

    public struct Decision: Equatable, Sendable {
        public var adapterOff = false
        public var reason: Reason?
        public var clearDischargeNow = false
        public var clearTopUp = false
        /// True when the Mac should be kept awake so the helper can finish a discharge.
        public var keepAwake = false
    }

    public static let safetyFloor = 10

    // Latches (hysteresis), kept between evaluations.
    public private(set) var sailing = false
    public private(set) var hot = false
    public private(set) var discharging = false

    public init() {}

    public mutating func decide(_ c: HelperConfig, _ i: Input) -> Decision {
        var d = Decision()

        guard i.pluggedIn else { sailing = false; discharging = false; hot = false; return d }

        if c.topUp {
            if i.percent >= 100 { d.clearTopUp = true } else { sailing = false; discharging = false; return d }
        }
        if i.percent <= Self.safetyFloor { sailing = false; discharging = false; return d }

        // Heat protection, 2°C hysteresis.
        if c.heatProtection, let t = i.temperatureC {
            if t >= c.heatThresholdC { hot = true } else if t <= c.heatThresholdC - 2 { hot = false }
        } else { hot = false }

        // Discharge (manual one-shot or automatic) down to the limit.
        let wantDischarge = c.dischargeNow || c.autoDischarge
        if !wantDischarge { discharging = false }
        else if i.percent > c.limit { discharging = true }
        if i.percent <= c.limit {
            discharging = false
            if c.dischargeNow { d.clearDischargeNow = true }
        }

        // Limits macOS can't hold exactly (below 80 or off-step): sail between limit-range and limit.
        if HelperConfig.nativeCeiling(for: c.limit) != c.limit {
            if i.percent >= c.limit { sailing = true } else if i.percent <= c.limit - c.sailingRange { sailing = false }
        } else { sailing = false }

        let clamshellBlocked = i.lidClosed && !c.dischargeInClamshell

        if hot {
            d.adapterOff = true; d.reason = .hot
        } else if i.sleeping {
            if c.stopChargingWhenSleeping { d.adapterOff = true; d.reason = .sleeping }
            // Otherwise leave the adapter on while asleep; the native ceiling bounds the charge.
        } else if discharging && !clamshellBlocked {
            d.adapterOff = true; d.reason = .discharging
            d.keepAwake = c.preventSleepWhileDischarging
        } else if sailing && !clamshellBlocked {
            d.adapterOff = true; d.reason = .sailing
        }
        return d
    }
}
