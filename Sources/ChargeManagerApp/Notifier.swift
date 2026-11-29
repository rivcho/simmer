import ChargeCore
import Foundation
import UserNotifications

/// Posts user notifications for charging milestones. Detects events by diffing successive snapshots.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    struct Snapshot: Equatable {
        var percent: Int
        var plugged: Bool
        var limit: Int
        var limiting: Bool
        var hot: Bool
        var topUp: Bool
        var dischargeNow: Bool
        var calibrating: Bool
        var lastCalibrated: Date?
        var temperatureC: Double?
    }

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "notificationsEnabled"); if newValue { requestAuthorization() } }
    }

    private var previous: Snapshot?
    private var limitNotifiedThisPlug = false

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        if enabled { requestAuthorization() }
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func observe(_ now: Snapshot) {
        defer { previous = now }
        guard let prev = previous else { return }     // first sample is the baseline
        if !now.plugged { limitNotifiedThisPlug = false }
        guard enabled else { return }

        if now.plugged, now.limiting, !now.topUp, !now.calibrating, !limitNotifiedThisPlug,
           prev.percent < now.limit, now.percent >= now.limit {
            limitNotifiedThisPlug = true
            post("limit", "Charge limit reached",
                 "Battery is at \(now.percent)%. Charging stops here to protect battery health.")
        }
        if now.hot && !prev.hot {
            let t = now.temperatureC.map { String(format: " (%.0f °C)", $0) } ?? ""
            post("hot", "Charging paused: battery is hot",
                 "The battery is warm\(t). Charging resumes once it cools down.")
        }
        if let done = now.lastCalibrated, done != prev.lastCalibrated {
            post("calibration", "Calibration finished",
                 "The battery gauge has been recalibrated. Charging returns to your \(now.limit)% limit.")
        }
        if prev.topUp && !now.topUp && now.percent >= 99 {
            post("topup", "Fully charged",
                 now.limiting ? "Top-up complete. Your \(now.limit)% limit is active again." : "Battery is at 100%.")
        }
        if prev.dischargeNow && !now.dischargeNow && now.percent <= now.limit + 1 {
            post("discharge", "Discharge complete", "Battery is at \(now.percent)%. Running on adapter power again.")
        }
    }

    private func post(_ id: String, _ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        // Fixed identifiers per kind, so repeats replace rather than pile up.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "chargemanager.\(id)", content: c, trigger: nil))
    }

    // Show banners even while the popover (and so the app) is active.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
