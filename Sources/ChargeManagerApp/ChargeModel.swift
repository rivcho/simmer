import AppKit
import ChargeCore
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

    private let native = try? NativeChargeLimit()
    private var timer: Timer?
    private var source: CFRunLoopSource?

    init() {
        supported = native?.isSupported ?? false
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
        conflictingApp = NSWorkspace.shared.runningApplications
            .first { ($0.bundleIdentifier ?? "").hasPrefix("com.apphousekitchen.aldente") }?.localizedName
    }

    // MARK: settings

    func update(_ change: (inout HelperConfig) -> Void) {
        var c = config
        change(&c)
        c = c.validated()
        if !helperRunning { c.limit = c.limit >= 100 ? 100 : NativeChargeLimit.snap(max(80, c.limit)) }
        do {
            if helperInstalled { try c.save() }
            if c.limit != config.limit || nativeLimit == nil && c.limit < 100 {
                try native?.setLimit(c.limit >= 100 ? nil : HelperConfig.nativeCeiling(for: c.limit))
            }
            if c.limit < 100 { preferredLimit = c.limit }
            config = c
            lastError = nil
        } catch {
            lastError = "Couldn't save settings: \(error.localizedDescription)"
        }
        refresh()
    }

    func setLimiting(_ on: Bool) { update { $0.limit = on ? preferredLimit : 100 } }

    func topUp() {
        do {
            try native?.chargeToFullOnce()
            if helperInstalled { update { $0.topUp = true; $0.dischargeNow = false } }
        } catch { lastError = "\(error)" }
    }

    func dischargeNow() { update { $0.dischargeNow = true; $0.topUp = false } }
    func cancelOneShots() { update { $0.dischargeNow = false; $0.topUp = false } }

    // MARK: helper install

    func checkHelperVersion() {
        let bundled = resource("chargemanagerd")
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            let outdated = fm.fileExists(atPath: HelperPaths.binary)
                && fm.fileExists(atPath: bundled)
                && !fm.contentsEqual(atPath: bundled, andPath: HelperPaths.binary)
            await MainActor.run { self.helperOutdated = outdated }
        }
    }

    func installHelper() { runPrivileged("install-helper.sh", args: [resource("chargemanagerd")]) }
    func uninstallHelper() { runPrivileged("uninstall-helper.sh", args: []) }

    private func resource(_ name: String) -> String {
        Bundle.main.resourceURL!.appendingPathComponent(name).path
    }

    private func runPrivileged(_ script: String, args: [String]) {
        let quoted = ([resource(script)] + args).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let cmd = quoted.joined(separator: " ").replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        do shell script "\(cmd)" with prompt "ChargeManager needs to install or update its charging helper." with administrator privileges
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
        if helperRunning, config.topUp { return "Topping up to 100%" }
        if helperRunning, let reason = helper?.reason { return reason }
        if battery.isCharging { return "Charging" }
        if battery.isPluggedIn {
            if isLimiting, battery.percent >= config.limit - 1 { return "Holding at limit" }
            return battery.isFullyCharged ? "Fully charged" : "Plugged in, not charging"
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

    /// Bolt-in-a-circle family, so it doesn't look like the system battery icon.
    var menuBarSymbol: String {
        if adapterCutByHelper { return "bolt.slash.circle.fill" }     // discharging / sailing / heat pause
        if battery.isCharging { return "bolt.circle.fill" }           // charging
        if battery.isPluggedIn { return "bolt.slash.circle" }         // plugged in, held at limit
        return "bolt.circle"                                          // on battery
    }
}
