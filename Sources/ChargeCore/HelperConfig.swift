import Foundation

public enum HelperPaths {
    public static let label = "dev.chargemanager.helper"
    public static let directory = "/Library/Application Support/ChargeManager"
    public static let config = directory + "/config.json"
    public static let status = directory + "/status.json"
    public static let binary = "/Library/PrivilegedHelperTools/" + label
    public static let plist = "/Library/LaunchDaemons/\(label).plist"
    public static let version = 1
}

public enum LowPowerPolicy: String, Codable, CaseIterable, Sendable {
    case unmanaged, onBattery, belowThreshold
}

/// Settings written by the app (admin users only) and enforced by the root helper.
/// Unknown/missing fields fall back to defaults, so older files keep working.
public struct HelperConfig: Codable, Equatable, Sendable {
    public var limit = 80                       // charge ceiling, 20...100
    public var sailingRange = 3                 // % allowed to drift below the limit before recharging
    public var autoDischarge = false            // drain to the limit whenever plugged in above it
    public var dischargeNow = false             // one-shot discharge; helper clears it at the limit
    public var dischargeInClamshell = false
    public var preventSleepWhileDischarging = true
    public var heatProtection = false
    public var heatThresholdC = 35.0
    public var stopChargingWhenSleeping = false
    public var controlMagSafeLED = false
    public var lowPowerMode = LowPowerPolicy.unmanaged
    public var lowPowerThreshold = 20
    public var topUp = false                    // one-shot charge to 100%; helper clears it when full
    public var calibrationRequest: String?      // set (new UUID) to start a calibration, nil to cancel
    public var calibrationHoldMinutes = 60
    public var calibrationDischargeTo = 15

    public init() {}

    public func validated() -> HelperConfig {
        var c = self
        c.limit = min(100, max(20, c.limit))
        c.sailingRange = min(20, max(1, c.sailingRange))
        c.heatThresholdC = min(50, max(25, c.heatThresholdC))
        c.lowPowerThreshold = min(80, max(5, c.lowPowerThreshold))
        c.calibrationHoldMinutes = min(240, max(0, c.calibrationHoldMinutes))
        c.calibrationDischargeTo = min(50, max(ChargePolicy.safetyFloor + 1, c.calibrationDischargeTo))
        return c
    }

    /// The macOS native limit to use as a hard ceiling: exact when the limit is an allowed step,
    /// otherwise the next step up (the helper enforces the rest).
    public static func nativeCeiling(for limit: Int) -> Int {
        NativeChargeLimit.allowedLimits.first { $0 >= limit } ?? 100
    }

    public static func load(from path: String = HelperPaths.config) -> HelperConfig {
        guard let data = FileManager.default.contents(atPath: path) else { return HelperConfig() }
        return decodeMerged(data) ?? HelperConfig()
    }

    /// Decodes `data` on top of the defaults, so partial files are fine.
    static func decodeMerged(_ data: Data) -> HelperConfig? {
        guard let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(HelperConfig())) as? [String: Any],
              let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let merged = try? JSONSerialization.data(withJSONObject: base.merging(file) { $1 })
        else { return nil }
        return (try? JSONDecoder().decode(HelperConfig.self, from: merged))?.validated()
    }

    public func save(to path: String = HelperPaths.config) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

/// Written by the helper, read by the app.
public struct HelperStatus: Codable, Equatable, Sendable {
    public var version = HelperPaths.version
    public var updated = Date()
    public var adapterDisabled = false
    public var reason: String?
    public var temperatureC: Double?
    public var lidClosed = false
    public var lowPowerMode: Bool?
    public var lastError: String?
    public var calibration: CalibrationState?
    public var lastCalibrated: Date?

    public init() {}

    public static func load(from path: String = HelperPaths.status) -> HelperStatus? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(HelperStatus.self, from: data)
    }

    public func save(to path: String = HelperPaths.status) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        try enc.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
