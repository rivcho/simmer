import Foundation

/// Battery calibration: charge to 100%, rest there, drain low, then return to the normal limit.
/// Recalibrates the gauge so the reported percentage stays accurate. Driven by the helper; progress
/// lives in HelperStatus so it survives helper restarts and reboots.
public enum CalibrationPhase: String, Codable, Sendable {
    case charging, holding, discharging, done

    public var stepNumber: Int {
        switch self { case .charging: 1; case .holding: 2; case .discharging: 3; case .done: 4 }
    }
}

public struct CalibrationState: Codable, Equatable, Sendable {
    public var requestID: String          // matches HelperConfig.calibrationRequest
    public var phase: CalibrationPhase
    public var phaseStarted: Date
    public var started: Date

    public init(requestID: String, phase: CalibrationPhase, phaseStarted: Date, started: Date) {
        self.requestID = requestID; self.phase = phase; self.phaseStarted = phaseStarted; self.started = started
    }

    public var isActive: Bool { phase != .done }
    /// Phases where macOS's own limit has to be lifted so the battery can reach 100%.
    public var needsFullCharge: Bool { phase == .charging || phase == .holding }

    /// Advances the run. Returns nil when no calibration is requested.
    public static func advance(_ state: CalibrationState?, config c: HelperConfig,
                               percent: Int, pluggedIn: Bool, now: Date = Date()) -> CalibrationState? {
        guard let req = c.calibrationRequest else { return nil }
        guard var s = state, s.requestID == req else {
            return CalibrationState(requestID: req, phase: .charging, phaseStarted: now, started: now)
        }
        switch s.phase {
        case .charging:
            if percent >= 100 { s.phase = .holding; s.phaseStarted = now }
        case .holding:
            if !pluggedIn { s.phaseStarted = now }   // the rest at 100% must be on adapter power
            else if now.timeIntervalSince(s.phaseStarted) >= Double(c.calibrationHoldMinutes) * 60 {
                s.phase = .discharging; s.phaseStarted = now
            }
        case .discharging:
            if percent <= c.calibrationDischargeTo { s.phase = .done; s.phaseStarted = now }
        case .done:
            break
        }
        return s
    }
}
