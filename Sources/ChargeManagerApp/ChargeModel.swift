import AppKit
import ChargeCore
import ServiceManagement
import SwiftUI

@MainActor
final class ChargeModel: ObservableObject {
    @Published private(set) var battery = BatteryStatus.current()
    @Published private(set) var limit: Int?            // nil = not limiting
    @Published private(set) var supported = false
    @Published var lastError: String?
    @Published private(set) var conflictingApp: String?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    /// Last limit the user chose, so toggling on restores it.
    @AppStorage("preferredLimit") var preferredLimit = 80

    private let native = try? NativeChargeLimit()
    private var timer: Timer?
    private var source: CFRunLoopSource?

    init() {
        supported = native?.isSupported ?? false
        refresh()
        source = BatteryStatus.observe { [weak self] in Task { @MainActor in self?.refresh() } }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        battery = BatteryStatus.current()
        do { limit = try native?.activeLimit() } catch { lastError = "\(error)" }
        conflictingApp = NSWorkspace.shared.runningApplications
            .first { ($0.bundleIdentifier ?? "").hasPrefix("com.apphousekitchen.aldente") }?.localizedName
    }

    func setLimit(_ value: Int?) {
        guard let native else { lastError = "Charge limit API unavailable"; return }
        do {
            try native.setLimit(value)
            if let value { preferredLimit = value }
            lastError = nil
        } catch { lastError = "\(error)" }
        refresh()
    }

    func chargeToFull() {
        do { try native?.chargeToFullOnce(); lastError = nil } catch { lastError = "\(error)" }
        refresh()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { lastError = "Launch at login: \(error.localizedDescription)" }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    var stateText: String {
        if battery.isCharging { return "Charging" }
        if battery.isPluggedIn {
            if let limit, battery.percent >= limit - 1 { return "Holding at limit" }
            return battery.isFullyCharged ? "Fully charged" : "Plugged in, not charging"
        }
        return "On battery"
    }

    var menuBarSymbol: String {
        if battery.isCharging { return "battery.100percent.bolt" }
        switch battery.percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}
