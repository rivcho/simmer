import Foundation

/// One day of battery usage, aggregated by the helper. Times are in seconds.
public struct DailyHealth: Codable, Equatable, Sendable, Identifiable {
    public var date: String                 // yyyy-MM-dd, local time
    public var tracked: Double = 0          // seconds observed (the helper doesn't run during sleep)
    public var above90: Double = 0          // seconds with charge > 90%
    public var above80: Double = 0
    public var hot: Double = 0              // seconds with battery ≥ HealthRecorder.hotThreshold
    public var plugged: Double = 0
    public var charging: Double = 0
    public var socSeconds: Double = 0       // Σ charge% × seconds, for the average
    public var tempSeconds: Double = 0      // Σ °C × seconds
    public var tempTracked: Double = 0
    public var maxTemp: Double?
    public var cycleCount: Int?
    public var maxCapacityPercent: Int?     // macOS "Maximum Capacity" (what System Settings shows)
    public var nominalCapacity: Int?        // mAh, finer-grained than the percentage
    public var designCapacity: Int?

    public var id: String { date }
    public init(date: String) { self.date = date }

    public var averageCharge: Double? { tracked > 0 ? socSeconds / tracked : nil }
    public var averageTemp: Double? { tempTracked > 0 ? tempSeconds / tempTracked : nil }
    /// Capacity as a percentage. Prefers macOS's Maximum Capacity so charts match System Settings;
    /// falls back to nominal / design mAh when that isn't available.
    public var capacityPercent: Double? {
        if let m = maxCapacityPercent { return Double(m) }
        guard let n = nominalCapacity, let d = designCapacity, d > 0 else { return nil }
        return Double(n) * 100 / Double(d)
    }
    public var day: Date? { DailyHealth.formatter.date(from: date) }

    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// Accumulates samples into daily records. Used by the helper; files live in `directory`:
/// `daily.jsonl` (one finished day per line) and `today.json` (the day in progress).
public final class HealthRecorder {
    public struct Sample: Sendable {
        public var percent: Int
        public var temperatureC: Double?
        public var plugged: Bool
        public var charging: Bool
        public var cycleCount: Int?
        public var nominalCapacity: Int?
        public var designCapacity: Int?
        public var maxCapacityPercent: Int?
        public init(percent: Int, temperatureC: Double?, plugged: Bool, charging: Bool, cycleCount: Int?,
                    nominalCapacity: Int?, designCapacity: Int?, maxCapacityPercent: Int?) {
            self.percent = percent; self.temperatureC = temperatureC; self.plugged = plugged; self.charging = charging
            self.cycleCount = cycleCount; self.nominalCapacity = nominalCapacity; self.designCapacity = designCapacity
            self.maxCapacityPercent = maxCapacityPercent
        }
    }

    public static let hotThreshold = 35.0
    /// Gaps longer than this (sleep, helper restarts) aren't counted as observed time.
    static let maxGap: TimeInterval = 120

    let directory: URL
    var calendar: Calendar
    public private(set) var today: DailyHealth?
    private var lastSample: Date?
    private var lastSaved = Date.distantPast

    public init(directory: URL, calendar: Calendar = .current) {
        self.directory = directory
        self.calendar = calendar
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: directory.appendingPathComponent("today.json")) {
            today = try? JSONDecoder().decode(DailyHealth.self, from: data)
        }
    }

    private lazy var keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = calendar.timeZone
        return f
    }()

    func dayKey(_ d: Date) -> String { keyFormatter.string(from: d) }

    public func record(_ s: Sample, at now: Date = Date()) {
        let key = dayKey(now)
        if let t = today, t.date != key {
            append(t)
            today = nil
            lastSample = nil
        }
        var day = today ?? DailyHealth(date: key)

        if let last = lastSample {
            let dt = now.timeIntervalSince(last)
            if dt > 0 && dt <= Self.maxGap {
                day.tracked += dt
                if s.percent > 90 { day.above90 += dt }
                if s.percent > 80 { day.above80 += dt }
                if s.plugged { day.plugged += dt }
                if s.charging { day.charging += dt }
                day.socSeconds += Double(s.percent) * dt
                if let t = s.temperatureC {
                    day.tempSeconds += t * dt
                    day.tempTracked += dt
                    if t >= Self.hotThreshold { day.hot += dt }
                }
            }
        }
        if let t = s.temperatureC { day.maxTemp = max(day.maxTemp ?? t, t) }
        day.cycleCount = s.cycleCount ?? day.cycleCount
        day.nominalCapacity = s.nominalCapacity ?? day.nominalCapacity
        day.designCapacity = s.designCapacity ?? day.designCapacity
        day.maxCapacityPercent = s.maxCapacityPercent ?? day.maxCapacityPercent

        today = day
        lastSample = now
        if now.timeIntervalSince(lastSaved) >= 60 { saveToday(); lastSaved = now }
    }

    /// Writes the day in progress (call on shutdown too).
    public func saveToday() {
        guard let today, let data = try? JSONEncoder().encode(today) else { return }
        let url = directory.appendingPathComponent("today.json")
        try? data.write(to: url, options: .atomic)
        chmod(url.path, 0o644)
    }

    private func append(_ day: DailyHealth) {
        guard var line = try? JSONEncoder().encode(day) else { return }
        line.append(0x0A)
        let url = directory.appendingPathComponent("daily.jsonl")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line); try? h.close()
        } else {
            try? line.write(to: url)
            chmod(url.path, 0o644)
        }
    }
}

public enum HealthHistory {
    /// `CHARGEMANAGER_HISTORY_DIR` overrides the location (used for UI previews with sample data).
    public static let directory = ProcessInfo.processInfo.environment["CHARGEMANAGER_HISTORY_DIR"].map { URL(fileURLWithPath: $0) }
        ?? URL(fileURLWithPath: HelperPaths.directory).appendingPathComponent("history")

    /// All finished days plus today, oldest first.
    public static func load(from dir: URL = directory) -> [DailyHealth] {
        var days: [DailyHealth] = []
        if let text = try? String(contentsOf: dir.appendingPathComponent("daily.jsonl"), encoding: .utf8) {
            let dec = JSONDecoder()
            for line in text.split(separator: "\n") {
                if let d = try? dec.decode(DailyHealth.self, from: Data(line.utf8)) { days.append(d) }
            }
        }
        if let data = try? Data(contentsOf: dir.appendingPathComponent("today.json")),
           let t = try? JSONDecoder().decode(DailyHealth.self, from: data),
           !days.contains(where: { $0.date == t.date }) {
            days.append(t)
        }
        return days.sorted { $0.date < $1.date }
    }

    public struct Projection: Equatable, Sendable {
        public var percentPerYear: Double      // negative = losing capacity
        public var yearsUntil80: Double?       // nil if not declining
    }

    public static let minimumDaysForProjection = 30

    /// Linear fit of capacity over time. Needs at least 30 days between first and last capacity reading.
    public static func projection(_ days: [DailyHealth]) -> Projection? {
        let points = days.compactMap { d -> (Double, Double)? in
            guard let t = d.day?.timeIntervalSince1970, let c = d.capacityPercent else { return nil }
            return (t / 86400, c)
        }
        guard points.count >= 10, let first = points.first, let last = points.last,
              last.0 - first.0 >= Double(minimumDaysForProjection) else { return nil }
        let n = Double(points.count)
        let mx = points.map(\.0).reduce(0, +) / n, my = points.map(\.1).reduce(0, +) / n
        let sxx = points.map { ($0.0 - mx) * ($0.0 - mx) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        let slope = points.map { ($0.0 - mx) * ($0.1 - my) }.reduce(0, +) / sxx   // % per day
        let perYear = slope * 365
        let current = my + slope * (last.0 - mx)
        let years: Double? = slope < 0 && current > 80 ? (current - 80) / -perYear : nil
        return Projection(percentPerYear: perYear, yearsUntil80: years)
    }
}
