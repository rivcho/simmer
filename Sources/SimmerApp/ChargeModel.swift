import AppKit
import SimmerCore
import ServiceManagement
import SwiftUI

@MainActor
final class ChargeModel: ObservableObject {
    @Published private(set) var battery = BatteryStatus.current()
    @Published private(set) var temperatureC = SMC.batteryTemperature
    /// macOS's own "Maximum Capacity" (matches System Settings); falls back to our estimate.
    @Published private(set) var maximumCapacity: Int?
    private var healthCheckedAt = Date.distantPast
    @Published private(set) var nativeLimit: Int?
    @Published private(set) var supported = false
    @Published private(set) var helper: HelperStatus?
    @Published private(set) var helperInstalled = false
    /// The installed helper differs from the one bundled in this app (e.g. after an app update).
    @Published private(set) var helperOutdated = false
    @Published private(set) var config = HelperConfig.load()
    @Published private(set) var conflictingApp: String?
    @Published var lastError: String?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    @AppStorage("preferredLimit") private var preferredLimit = 80

    /// Schedule rules live in the app (it also drives the macOS limit they depend on).
    @Published private(set) var rules: [ScheduleRule] = ChargeModel.loadRules() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: "scheduleRules") }
    }
    private var lastFired: [String: Date] = (UserDefaults.standard.dictionary(forKey: "scheduleLastFired") as? [String: Date]) ?? [:] {
        didSet { UserDefaults.standard.set(lastFired, forKey: "scheduleLastFired") }
    }

    private let native = try? NativeChargeLimit()
    let notifier = Notifier()
    /// Set by the app delegate; shows the Settings window.
    var showSettingsWindow: () -> Void = {}
    @Published var settingsPage: SettingsView.Page = .health

    func openSettings(_ page: SettingsView.Page? = nil) {
        if let page { settingsPage = page }
        showSettingsWindow()
    }
    @Published var notificationsEnabled = true {
        didSet { if notifier.enabled != notificationsEnabled { notifier.enabled = notificationsEnabled } }
    }
    private var timer: Timer?
    private var source: CFRunLoopSource?

    init() {
        if Self.migrateFromChargeManager() {
            // Stored properties were initialised before migration; reload them.
            rules = Self.loadRules()
            lastFired = (UserDefaults.standard.dictionary(forKey: "scheduleLastFired") as? [String: Date]) ?? [:]
        }
        supported = native?.isSupported ?? false
        notificationsEnabled = notifier.enabled
        // Re-register so the login item points at this copy of the app (e.g. after moving to /Applications).
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.register() }
        refresh()
        checkHelperVersion()
        source = BatteryStatus.observe { [weak self] in Task { @MainActor in self?.refresh() } }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Helper is installed and has reported in the last 30 seconds.
    var helperRunning: Bool { helperInstalled && (helper.map { -$0.updated.timeIntervalSinceNow < 30 } ?? false) }
    var isLimiting: Bool { config.limit < 100 }

    func refresh() {
        battery = BatteryStatus.current()
        if -healthCheckedAt.timeIntervalSinceNow > 600 {
            healthCheckedAt = Date()
            Task.detached(priority: .utility) {
                let v = BatteryHealth.systemMaximumCapacity()
                await MainActor.run { self.maximumCapacity = v }
            }
        }
        temperatureC = SMC.batteryTemperature
        helperInstalled = FileManager.default.fileExists(atPath: HelperPaths.binary)
        helper = HelperStatus.load()
        if helperInstalled { config = HelperConfig.load() }
        do { nativeLimit = try native?.activeLimit() } catch { lastError = "\(error)" }
        if !helperInstalled { config.limit = nativeLimit ?? 100 }
        reconcileNativeLimit()
        runDueRules()
        notifier.observe(.init(
            percent: battery.percent,
            plugged: SMC.adapterConnected ?? battery.isPluggedIn,   // stays true while the helper cuts the adapter
            limit: config.limit, limiting: isLimiting,
            hot: helperRunning && helper?.reason == ChargePolicy.Reason.hot.rawValue,
            topUp: config.topUp, dischargeNow: config.dischargeNow,
            calibrating: isCalibrating, lastCalibrated: helper?.lastCalibrated,
            temperatureC: temperatureC))
        conflictingApp = NSWorkspace.shared.runningApplications
            .first { ($0.bundleIdentifier ?? "").hasPrefix("com.apphousekitchen.aldente") }?.localizedName
    }

    // MARK: settings

    func update(_ change: (inout HelperConfig) -> Void) {
        // Start from the file, not our copy: the helper also writes it (clearing one-shot flags).
        var c = helperInstalled ? HelperConfig.load() : config
        change(&c)
        c = c.validated()
        if !helperRunning { c.limit = c.limit >= 100 ? 100 : NativeChargeLimit.snap(max(80, c.limit)) }
        do {
            if helperInstalled {
                try c.save()
            } else if c.limit != config.limit || nativeLimit == nil && c.limit < 100 {
                try native?.setLimit(c.limit >= 100 ? nil : c.limit)
            }
            if c.limit < 100 { preferredLimit = c.limit }
            config = c
            lastError = nil
        } catch {
            lastError = "Couldn't save settings: \(error.localizedDescription)"
        }
        refresh()
    }

    /// With the helper, the macOS limit follows the config: lifted to 100% for top-ups and the first
    /// half of a calibration, otherwise the native step at or above the chosen limit.
    private func reconcileNativeLimit() {
        guard helperRunning, supported, let native else { return }
        var needsFull = config.topUp || config.limit >= 100
        if let req = config.calibrationRequest {
            let cal = helper?.calibration
            needsFull = needsFull || cal == nil || cal?.requestID != req || cal?.needsFullCharge == true
        }
        let ceiling = HelperConfig.nativeCeiling(for: config.limit)
        let desired: Int? = needsFull || ceiling >= 100 ? nil : ceiling
        guard desired != nativeLimit else { return }
        do {
            try native.setLimit(desired)
            nativeLimit = try native.activeLimit()
        } catch { lastError = "\(error)" }
    }

    func setLimiting(_ on: Bool) { update { $0.limit = on ? preferredLimit : 100 } }

    func topUp() {
        if helperRunning {
            update { $0.topUp = true; $0.dischargeNow = false }
        } else {
            do { try native?.chargeToFullOnce() } catch { lastError = "\(error)" }
        }
    }

    func dischargeNow() { update { $0.dischargeNow = true; $0.topUp = false } }
    func cancelOneShots() { update { $0.dischargeNow = false; $0.topUp = false } }

    // MARK: migration

    /// The app used to be called ChargeManager (bundle id dev.chargemanager.app). Carry its preferences
    /// and schedule over once, and keep launch-at-login on.
    @discardableResult
    private static func migrateFromChargeManager() -> Bool {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "migratedFromChargeManager"),
              let old = UserDefaults(suiteName: "dev.chargemanager.app") else { return false }
        d.set(true, forKey: "migratedFromChargeManager")
        let keys = ["preferredLimit", "scheduleRules", "scheduleLastFired", "notificationsEnabled"]
        var found = false
        for k in keys { if let v = old.object(forKey: k) { d.set(v, forKey: k); found = true } }
        if found, SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
        return found
    }

    // MARK: calibration

    var calibration: CalibrationState? {
        guard let req = config.calibrationRequest, let cal = helper?.calibration, cal.requestID == req else { return nil }
        return cal
    }
    var isCalibrating: Bool {
        config.calibrationRequest != nil && (calibration?.isActive ?? true)
    }

    func startCalibration() {
        update { $0.calibrationRequest = UUID().uuidString; $0.topUp = false; $0.dischargeNow = false }
    }
    func cancelCalibration() { update { $0.calibrationRequest = nil } }

    // MARK: schedule

    private static func loadRules() -> [ScheduleRule] {
        guard let data = UserDefaults.standard.data(forKey: "scheduleRules") else { return [] }
        return (try? JSONDecoder().decode([ScheduleRule].self, from: data)) ?? []
    }

    func saveRule(_ rule: ScheduleRule) {
        lastFired[rule.id.uuidString] = Date()     // don't fire immediately for a time earlier today
        if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i] = rule } else { rules.append(rule) }
        rules.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
    }

    func setRule(_ id: UUID, enabled: Bool) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[i].enabled = enabled
        if enabled { lastFired[id.uuidString] = Date() }
    }

    func deleteRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        lastFired[id.uuidString] = nil
    }

    private func runDueRules() {
        let now = Date()
        for rule in rules where rule.isDue(now: now, lastFired: lastFired[rule.id.uuidString] ?? .distantPast) {
            lastFired[rule.id.uuidString] = now
            switch rule.action {
            case .topUp: topUp()
            case .setLimit: update { $0.limit = rule.limit }
            case .discharge: if helperRunning { dischargeNow() }
            case .calibrate: if helperRunning { startCalibration() }
            }
        }
    }

    // MARK: helper install

    func checkHelperVersion() {
        let bundled = resource("simmerd")
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            let outdated = fm.fileExists(atPath: HelperPaths.binary)
                && fm.fileExists(atPath: bundled)
                && !fm.contentsEqual(atPath: bundled, andPath: HelperPaths.binary)
            await MainActor.run { self.helperOutdated = outdated }
        }
    }

    func installHelper() { runPrivileged("install-helper.sh", args: [resource("simmerd")]) }
    func uninstallHelper() { runPrivileged("uninstall-helper.sh", args: []) }

    private func resource(_ name: String) -> String {
        Bundle.main.resourceURL!.appendingPathComponent(name).path
    }

    private func runPrivileged(_ script: String, args: [String]) {
        let quoted = ([resource(script)] + args).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let cmd = quoted.joined(separator: " ").replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        do shell script "\(cmd)" with prompt "Simmer needs to install or update its charging helper." with administrator privileges
        """
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err, (err[NSAppleScript.errorNumber] as? Int) != -128 {   // -128 = user cancelled
            lastError = err[NSAppleScript.errorMessage] as? String ?? "Helper install failed"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.refresh()
            self?.checkHelperVersion()
            if let self, self.helperInstalled { self.update { _ in } }   // push current limit to the helper
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { lastError = "Launch at login: \(error.localizedDescription)" }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: presentation

    var adapterCutByHelper: Bool { helperRunning && helper?.adapterDisabled == true }

    var stateText: String {
        if helperRunning, config.topUp { return "Topping up" }
        if helperRunning, let reason = helper?.reason {
            // Raw values are the helper's status.json format (older helpers still send them), so shorten them only here,
            // to fit one line beside the percentage.
            switch ChargePolicy.Reason(rawValue: reason) {
            case .hot: return "Too hot to charge"
            case .sleeping: return "Paused for sleep"
            case .calibratingCharge, .calibratingHold, .calibratingDischarge: return "Calibrating"
            default: return reason
            }
        }
        if battery.isCharging { return "Charging" }
        if battery.isPluggedIn {
            if isLimiting, battery.percent >= config.limit - 1 { return "Holding at limit" }
            return battery.isFullyCharged ? "Fully charged" : "Not charging"
        }
        return "On battery"
    }

    var limitDescription: String {
        guard isLimiting else { return "Charges to 100%" }
        if HelperConfig.nativeCeiling(for: config.limit) == config.limit {
            return "macOS holds the charge at \(config.limit)% on adapter power"
        }
        return "Sails between \(config.limit - config.sailingRange)% and \(config.limit)%"
    }
}
