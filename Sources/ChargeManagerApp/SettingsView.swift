import ChargeCore
import SwiftUI

/// Settings window with a sidebar, like System Settings.
struct SettingsView: View {
    @EnvironmentObject var m: ChargeModel
    @State private var page: Page = .charging

    enum Page: String, CaseIterable, Identifiable {
        case charging = "Charging", protection = "Protection", power = "Power & MagSafe",
             calibration = "Calibration", schedule = "Schedule", general = "General"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .charging: "bolt"
            case .protection: "thermometer.medium"
            case .power: "powerplug"
            case .calibration: "scope"
            case .schedule: "calendar"
            case .general: "gearshape"
            }
        }
        var needsHelper: Bool { self != .general && self != .schedule }
    }

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { p in
                Label(p.rawValue, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                if page.needsHelper && !m.helperRunning {
                    helperRequired
                } else {
                    detail
                }
            }
            .navigationTitle(page.rawValue)
        }
        .tint(.brand)
        .frame(minWidth: 640, minHeight: 440)
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .charging: charging
        case .protection: protection
        case .power: power
        case .calibration: calibration
        case .schedule: schedule
        case .general: general
        }
    }

    // MARK: pages

    private var charging: some View {
        Form {
            Section {
                Toggle("Automatic discharge to limit", isOn: binding(\.autoDischarge))
                Toggle("Keep Mac awake while discharging", isOn: binding(\.preventSleepWhileDischarging))
                Toggle("Discharge with the lid closed", isOn: binding(\.dischargeInClamshell))
            } header: { Text("Discharge") } footer: {
                Text("Automatic discharge drains the battery to the limit whenever you plug in above it. With the lid closed, discharging pauses unless allowed, so the Mac doesn't sleep or lose external displays.")
            }
            Section {
                Stepper(value: binding(\.sailingRange), in: 1...20) {
                    LabeledContent("Sailing range", value: "\(m.config.sailingRange)%")
                }
            } header: { Text("Sailing") } footer: {
                Text("For limits macOS can't hold exactly (below 80% or between steps), the battery drifts down this far below the limit before charging again.")
            }
        }
        .formStyle(.grouped)
    }

    private var protection: some View {
        Form {
            Section {
                Toggle("Heat protection", isOn: binding(\.heatProtection))
                if m.config.heatProtection {
                    Stepper(value: binding(\.heatThresholdC), in: 25...50, step: 1) {
                        LabeledContent("Pause charging above", value: "\(Int(m.config.heatThresholdC)) °C")
                    }
                }
                if let t = m.temperatureC {
                    LabeledContent("Battery temperature", value: String(format: "%.1f °C", t))
                }
            } footer: { Text("Charging resumes once the battery is 2 °C below the threshold.") }
            Section {
                Toggle("Stop charging while sleeping", isOn: binding(\.stopChargingWhenSleeping))
            } footer: {
                Text("The Mac runs on battery during sleep, so the charge slowly drops overnight. When off, macOS's own limit still applies while asleep.")
            }
        }
        .formStyle(.grouped)
    }

    private var power: some View {
        Form {
            Section {
                Toggle("Control MagSafe LED", isOn: binding(\.controlMagSafeLED))
            } footer: { Text("Amber while charging, green while holding or discharging.") }
            Section {
                Picker("Low Power Mode", selection: binding(\.lowPowerMode)) {
                    Text("Don't change").tag(LowPowerPolicy.unmanaged)
                    Text("On battery").tag(LowPowerPolicy.onBattery)
                    Text("Below threshold").tag(LowPowerPolicy.belowThreshold)
                }
                if m.config.lowPowerMode == .belowThreshold {
                    Stepper(value: binding(\.lowPowerThreshold), in: 5...80, step: 5) {
                        LabeledContent("Turn on below", value: "\(m.config.lowPowerThreshold)%")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var calibration: some View {
        Form {
            Section {
                if m.isCalibrating {
                    CalibrationStatus()
                    Button("Cancel calibration", role: .destructive) { m.cancelCalibration() }
                } else {
                    LabeledContent("Last calibrated", value: lastCalibrated)
                    Button("Start calibration") { m.startCalibration() }
                }
            } footer: {
                Text("Charges to 100%, rests for \(m.config.calibrationHoldMinutes) minutes, drains to \(m.config.calibrationDischargeTo)%, then returns to your limit. Recalibrates the battery gauge; takes a few hours. Best done every one to two months.")
            }
        }
        .formStyle(.grouped)
    }

    private var schedule: some View {
        Form {
            Section {
                ScheduleList()
            } footer: {
                Text("Missed runs (Mac asleep or off) still happen when it wakes, if less than 6 hours late. Discharge and calibration need the helper.")
            }
        }
        .formStyle(.grouped)
    }

    private var general: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                Toggle("Notifications", isOn: $m.notificationsEnabled)
            } footer: {
                Text("Notifies you when the limit is reached, when charging pauses because the battery is hot, and when a top-up, discharge or calibration finishes.")
            }
            Section("Charging helper") {
                LabeledContent("Status", value: m.helperRunning ? (m.helperOutdated ? "Running (update available)" : "Running")
                               : m.helperInstalled ? "Not responding" : "Not installed")
                HStack {
                    if !m.helperRunning || m.helperOutdated {
                        Button(m.helperInstalled ? "Update helper…" : "Install helper…") { m.installHelper() }
                    }
                    if m.helperInstalled {
                        Button("Uninstall helper…", role: .destructive) { m.uninstallHelper() }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var helperRequired: some View {
        ContentUnavailableView {
            Label("Charging helper required", systemImage: "lock.shield")
        } description: {
            Text("These settings need the ChargeManager helper, which controls charging at the hardware level.")
        } actions: {
            Button(m.helperInstalled ? "Reinstall helper…" : "Install helper…") { m.installHelper() }
        }
    }

    // MARK: helpers

    private var lastCalibrated: String {
        guard let d = m.helper?.lastCalibrated else { return "Never" }
        return d.formatted(.relative(presentation: .named))
    }

    private func binding<T>(_ kp: WritableKeyPath<HelperConfig, T>) -> Binding<T> {
        Binding(get: { m.config[keyPath: kp] }, set: { v in m.update { $0[keyPath: kp] = v } })
    }
}
