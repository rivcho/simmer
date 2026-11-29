import Foundation

public enum ScheduleAction: String, Codable, CaseIterable, Sendable {
    case topUp, setLimit, discharge, calibrate

    public var title: String {
        switch self {
        case .topUp: "Top up to 100%"
        case .setLimit: "Set limit"
        case .discharge: "Discharge to limit"
        case .calibrate: "Calibrate"
        }
    }
}

/// "Every Fri at 08:00, top up to 100%". Evaluated by the app.
public struct ScheduleRule: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var enabled = true
    public var weekdays: Set<Int> = [2, 3, 4, 5, 6]   // Calendar weekday: 1 = Sunday ... 7 = Saturday
    public var hour = 8
    public var minute = 0
    public var action = ScheduleAction.topUp
    public var limit = 80                              // for .setLimit

    public init() {}

    /// The most recent scheduled time at or before `now`, looking back one week.
    public func lastOccurrence(onOrBefore now: Date, calendar cal: Calendar = .current) -> Date? {
        guard !weekdays.isEmpty else { return nil }
        for back in 0...7 {
            guard let day = cal.date(byAdding: .day, value: -back, to: now),
                  weekdays.contains(cal.component(.weekday, from: day)),
                  let t = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  t <= now else { continue }
            return t
        }
        return nil
    }

    /// Whether the rule should fire now, given when it last fired. Missed runs (Mac asleep or off)
    /// still fire if they're less than `grace` old.
    public func isDue(now: Date, lastFired: Date, grace: TimeInterval = 6 * 3600, calendar: Calendar = .current) -> Bool {
        guard enabled, let t = lastOccurrence(onOrBefore: now, calendar: calendar) else { return false }
        return t > lastFired && now.timeIntervalSince(t) <= grace
    }

    public var daysDescription: String {
        let names = Calendar.current.shortWeekdaySymbols
        switch weekdays {
        case Set(1...7): return "Every day"
        case [2, 3, 4, 5, 6]: return "Weekdays"
        case [1, 7]: return "Weekends"
        default:
            // Monday-first ordering
            return [2, 3, 4, 5, 6, 7, 1].filter(weekdays.contains).map { names[$0 - 1] }.joined(separator: ", ")
        }
    }

    public var actionDescription: String { action == .setLimit ? "Set limit to \(limit)%" : action.title }
}
