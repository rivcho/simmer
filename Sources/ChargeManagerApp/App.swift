import ChargeCore
import SwiftUI

@main
struct ChargeManagerApp: App {
    @StateObject private var model = ChargeModel()

    var body: some Scene {
        MenuBarExtra {
            PanelView().environmentObject(model)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: model.menuBarSymbol)
                Text("\(model.battery.percent)%")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

struct PanelView: View {
    @EnvironmentObject var m: ChargeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            limitSection
            Divider()
            if m.helperRunning {
                featureSections
                Divider()
            }
            details
            helperRow
            messages
            Divider()
            HStack {
                Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .font(.callout)
        }
        .padding(16)
        .frame(width: 330)
        .onAppear { m.refresh() }
    }

    // MARK: sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(m.battery.percent)%").font(.system(size: 34, weight: .semibold, design: .rounded))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.stateText).font(.headline)
                if m.adapterCutByHelper {
                    Text("Plugged in · running on battery").font(.caption).foregroundStyle(.secondary)
                } else if let mins = m.battery.minutesRemaining {
                    Text("\(mins / 60)h \(mins % 60)m \(m.battery.isCharging ? "to full" : "remaining")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    @ViewBuilder private var limitSection: some View {
        if !m.supported {
            Text("This Mac doesn't support the macOS charge limit (needs Apple Silicon and macOS 26 or later).")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            Toggle(isOn: Binding(get: { m.isLimiting }, set: { m.setLimiting($0) })) {
                Text("Limit charging").font(.headline)
            }
            .toggleStyle(.switch)

            if m.helperRunning {
                HStack {
                    Slider(value: Binding(get: { Double(m.config.limit) }, set: { v in m.update { $0.limit = Int(v) } }),
                           in: 20...95, step: 5)
                    Text("\(m.config.limit)%").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                .disabled(!m.isLimiting)
            } else {
                Picker("Stop at", selection: Binding(get: { m.isLimiting ? m.config.limit : 80 },
                                                     set: { v in m.update { $0.limit = v } })) {
                    ForEach([80, 85, 90, 95], id: \.self) { Text("\($0)%").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .disabled(!m.isLimiting)
            }
            Text(m.limitDescription).font(.caption).foregroundStyle(.secondary)

            HStack {
                Button { m.topUp() } label: { Label("Top up", systemImage: "bolt.fill") }
                    .disabled(!m.isLimiting || m.config.topUp)
                    .help("Charge to 100% once; the limit is restored afterwards.")
                if m.helperRunning {
                    Button { m.dischargeNow() } label: { Label("Discharge", systemImage: "arrow.down.circle") }
                        .disabled(m.config.dischargeNow || m.battery.percent <= m.config.limit)
                        .help("Run on battery while plugged in until the charge drops to the limit.")
                }
                if m.config.topUp || m.config.dischargeNow {
                    Button("Cancel") { m.cancelOneShots() }
                }
            }
        }
    }

    private var featureSections: some View {
        VStack(alignment: .leading, spacing: 6) {
            DisclosureGroup("Discharge & sailing") {
                VStack(alignment: .leading, spacing: 6) {
                    toggle("Automatic discharge to limit", \.autoDischarge,
                           help: "When plugged in above the limit, drain down to it.")
                    toggle("Discharge with lid closed", \.dischargeInClamshell,
                           help: "Off: discharging pauses in clamshell mode so the Mac doesn't sleep or lose external displays.")
                    toggle("Keep awake while discharging", \.preventSleepWhileDischarging)
                    Stepper("Sailing range: \(m.config.sailingRange)%", value: binding(\.sailingRange), in: 1...20)
                        .help("For limits macOS can't hold exactly, let the charge drift this far below the limit before recharging.")
                }
                .padding(.top, 4)
            }
            DisclosureGroup("Protection") {
                VStack(alignment: .leading, spacing: 6) {
                    toggle("Heat protection", \.heatProtection, help: "Pause charging while the battery is hot.")
                    if m.config.heatProtection {
                        Stepper("Pause above \(Int(m.config.heatThresholdC)) °C",
                                value: binding(\.heatThresholdC), in: 25...50, step: 1)
                    }
                    toggle("Stop charging while sleeping", \.stopChargingWhenSleeping,
                           help: "Runs on battery during sleep, so the charge slowly drops overnight.")
                }
                .padding(.top, 4)
            }
            DisclosureGroup("MagSafe & power") {
                VStack(alignment: .leading, spacing: 6) {
                    toggle("Control MagSafe LED", \.controlMagSafeLED,
                           help: "Amber while charging, green while holding or discharging.")
                    Picker("Low Power Mode", selection: binding(\.lowPowerMode)) {
                        Text("Don't change").tag(LowPowerPolicy.unmanaged)
                        Text("On battery").tag(LowPowerPolicy.onBattery)
                        Text("Below threshold").tag(LowPowerPolicy.belowThreshold)
                    }
                    if m.config.lowPowerMode == .belowThreshold {
                        Stepper("Below \(m.config.lowPowerThreshold)%", value: binding(\.lowPowerThreshold), in: 5...80, step: 5)
                    }
                }
                .padding(.top, 4)
            }
        }
        .font(.callout)
    }

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            if let h = m.battery.healthPercent { row("Health", "\(h)%") }
            if let c = m.battery.cycleCount { row("Cycles", "\(c)") }
            if let t = m.temperatureC { row("Temperature", String(format: "%.1f °C", t)) }
            if let w = m.battery.watts { row("Battery power", String(format: "%+.1f W", w)) }
        }
        .font(.callout)
    }

    @ViewBuilder private var helperRow: some View {
        if m.helperRunning {
            HStack {
                Label("Helper running", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                Spacer()
                Button("Uninstall") { m.uninstallHelper() }.buttonStyle(.link)
            }
            .font(.caption)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(m.helperInstalled ? "The helper is installed but not responding."
                     : "Install the helper for limits below 80%, discharge, sailing, heat protection, MagSafe LED and Low Power Mode control.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(m.helperInstalled ? "Reinstall helper…" : "Install helper…") { m.installHelper() }
            }
        }
    }

    @ViewBuilder private var messages: some View {
        if let app = m.conflictingApp {
            Label("\(app) is running and also controls charging. Quit it to avoid conflicts.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
        }
        if let err = m.lastError ?? m.helper?.lastError {
            Label(err, systemImage: "xmark.octagon.fill").font(.caption).foregroundStyle(.red)
        }
    }

    // MARK: helpers

    private func binding<T>(_ kp: WritableKeyPath<HelperConfig, T>) -> Binding<T> {
        Binding(get: { m.config[keyPath: kp] }, set: { v in m.update { $0[keyPath: kp] = v } })
    }

    private func toggle(_ title: String, _ kp: WritableKeyPath<HelperConfig, Bool>, help: String = "") -> some View {
        Toggle(title, isOn: binding(kp)).toggleStyle(.checkbox).help(help)
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).monospacedDigit()
        }
    }
}
