import ChargeCore
import SwiftUI

/// A soft rounded module, like Control Center tiles.
struct Card<Content: View>: View {
    var spacing: CGFloat = 12
    var verticalPadding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(.horizontal, 14)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct PanelView: View {
    @EnvironmentObject var m: ChargeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            limitCard
            if m.helperRunning { featuresCard }
            stats
            messages
            footer
        }
        .padding(20)
        .frame(width: 340)
        .onAppear { m.refresh() }
    }

    // MARK: header

    private var isHot: Bool { m.helper?.reason == ChargePolicy.Reason.hot.rawValue }

    private var stateColor: Color {
        if isHot { return .red }
        if m.adapterCutByHelper { return .orange }
        if m.battery.isCharging { return .green }
        return m.battery.isPluggedIn ? .blue : .secondary
    }

    private var stateIcon: String {
        if isHot { return "thermometer.high" }
        if m.adapterCutByHelper { return "arrow.down" }
        if m.battery.isCharging { return "bolt.fill" }
        return m.battery.isPluggedIn ? "powerplug.fill" : "battery.75percent"
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: stateIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(stateColor)
                    .frame(width: 36, height: 36)
                    .background(stateColor.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.stateText).font(.system(size: 14, weight: .semibold))
                    if let sub = subtitle {
                        Text(sub).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text("\(m.battery.percent)%")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            ChargeBar(percent: m.battery.percent, limit: m.isLimiting ? m.config.limit : nil, color: stateColor)
        }
    }

    /// Secondary line; never repeats the state text.
    private var subtitle: String? {
        if m.adapterCutByHelper { return "Plugged in, running on battery" }
        if let mins = m.battery.minutesRemaining {
            return "\(mins / 60)h \(mins % 60)m \(m.battery.isCharging ? "until full" : "remaining")"
        }
        if m.isLimiting { return "Limit \(m.config.limit)%" }
        return nil
    }

    // MARK: limit

    @ViewBuilder private var limitCard: some View {
        Card(spacing: 14) {
            if !m.supported {
                Text("This Mac doesn't support the macOS charge limit (needs Apple Silicon and macOS 26 or later).")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Charge limit").font(.system(size: 13, weight: .semibold))
                        Text(m.limitDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { m.isLimiting }, set: { m.setLimiting($0) }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                }

                if m.helperRunning {
                    HStack(alignment: .center, spacing: 12) {
                        Slider(value: Binding(get: { Double(m.config.limit) },
                                              set: { v in
                                                  let snapped = Int((v / 5).rounded()) * 5
                                                  if snapped != m.config.limit { m.update { $0.limit = snapped } }
                                              }),
                               in: 20...95)
                            .controlSize(.small)
                        Text("\(m.config.limit)%")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                    .disabled(!m.isLimiting)
                    .opacity(m.isLimiting ? 1 : 0.5)
                } else {
                    Picker("Stop at", selection: Binding(get: { m.isLimiting ? m.config.limit : 80 },
                                                         set: { v in m.update { $0.limit = v } })) {
                        ForEach([80, 85, 90, 95], id: \.self) { Text("\($0)%").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .disabled(!m.isLimiting)
                }

                HStack(spacing: 8) {
                    Button { m.topUp() } label: {
                        Label("Top up", systemImage: "bolt").frame(maxWidth: .infinity)
                    }
                    .disabled(!m.isLimiting || m.config.topUp || m.isCalibrating)
                    .help("Charge to 100% once; the limit is restored afterwards.")

                    if m.helperRunning {
                        Button { m.dischargeNow() } label: {
                            Label("Discharge", systemImage: "arrow.down").frame(maxWidth: .infinity)
                        }
                        .disabled(m.config.dischargeNow || m.battery.percent <= m.config.limit || m.isCalibrating)
                        .help("Run on battery while plugged in until the charge drops to the limit.")
                    }
                    if m.config.topUp || m.config.dischargeNow {
                        Button { m.cancelOneShots() } label: { Image(systemName: "xmark") }
                            .help("Cancel")
                    }
                }
            }
        }
    }

    // MARK: features

    private var featuresCard: some View {
        Card(spacing: 0, verticalPadding: 0) {   // rows carry their own, equal padding
            section("Discharge & sailing", "arrow.triangle.2.circlepath") {
                toggle("Automatic discharge to limit", \.autoDischarge,
                       help: "When plugged in above the limit, drain down to it.")
                toggle("Discharge with lid closed", \.dischargeInClamshell,
                       help: "Off: discharging pauses in clamshell mode so the Mac doesn't sleep or lose external displays.")
                toggle("Keep awake while discharging", \.preventSleepWhileDischarging)
                Stepper("Sailing range: \(m.config.sailingRange)%", value: binding(\.sailingRange), in: 1...20)
                    .help("For limits macOS can't hold exactly, let the charge drift this far below the limit before recharging.")
            }
            Divider().opacity(0.4)
            section("Protection", "thermometer.medium") {
                toggle("Heat protection", \.heatProtection, help: "Pause charging while the battery is hot.")
                if m.config.heatProtection {
                    Stepper("Pause above \(Int(m.config.heatThresholdC)) °C",
                            value: binding(\.heatThresholdC), in: 25...50, step: 1)
                        .padding(.leading, 20)
                }
                toggle("Stop charging while sleeping", \.stopChargingWhenSleeping,
                       help: "Runs on battery during sleep, so the charge slowly drops overnight.")
            }
            Divider().opacity(0.4)
            section("MagSafe, power & alerts", "powerplug") {
                Toggle("Notifications", isOn: $m.notificationsEnabled).toggleStyle(.checkbox)
                    .help("Charge limit reached, battery hot, top-up/discharge/calibration finished.")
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
            Divider().opacity(0.4)
            section("Calibration", "scope") { calibrationContent }
            Divider().opacity(0.4)
            section("Schedule", "calendar") { ScheduleList() }
        }
        .font(.callout)
    }

    @ViewBuilder private var calibrationContent: some View {
        if m.isCalibrating {
            let phase = m.calibration?.phase ?? .charging
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(phaseText(phase)).fontWeight(.medium)
                    Spacer()
                    Text("Step \(min(phase.stepNumber, 3)) of 3").font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(min(phase.stepNumber, 3) - 1) + phaseProgress(phase), total: 3)
                    .controlSize(.small)
                Text("Keep the charger connected. The Mac is kept awake until calibration finishes.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Cancel calibration", role: .destructive) { m.cancelCalibration() }
            }
        } else {
            Text("Charges to 100%, rests for \(m.config.calibrationHoldMinutes) min, drains to \(m.config.calibrationDischargeTo)%, then returns to your limit. Recalibrates the battery gauge; takes a few hours. Best done every 1–2 months.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Start calibration") { m.startCalibration() }
                Spacer()
                Text(lastCalibratedText).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func phaseText(_ p: CalibrationPhase) -> String {
        switch p {
        case .charging: "Charging to 100%"
        case .holding: "Resting at 100%"
        case .discharging: "Discharging to \(m.config.calibrationDischargeTo)%"
        case .done: "Finished"
        }
    }

    /// Progress within the current step, 0...1.
    private func phaseProgress(_ p: CalibrationPhase) -> Double {
        let pct = Double(m.battery.percent)
        switch p {
        case .charging: return min(1, pct / 100)
        case .holding:
            guard let start = m.calibration?.phaseStarted, m.config.calibrationHoldMinutes > 0 else { return 0 }
            return min(1, -start.timeIntervalSinceNow / Double(m.config.calibrationHoldMinutes * 60))
        case .discharging:
            let floor = Double(m.config.calibrationDischargeTo)
            return min(1, max(0, (100 - pct) / (100 - floor)))
        case .done: return 1
        }
    }

    private var lastCalibratedText: String {
        guard let d = m.helper?.lastCalibrated else { return "Never calibrated" }
        return "Last: " + d.formatted(.relative(presentation: .named))
    }

    private func section<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: @escaping () -> C) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 9) { content() }
                .padding(.top, 2)
                .padding(.bottom, 12)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(title).font(.system(size: 13, weight: .medium))
            }
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    // MARK: stats

    private var stats: some View {
        HStack(spacing: 0) {
            stat("Health", (m.maximumCapacity ?? m.battery.healthPercent).map { "\($0)%" }, "heart")
            statDivider
            stat("Cycles", m.battery.cycleCount.map(String.init), "arrow.clockwise")
            statDivider
            stat("Temp", m.temperatureC.map { String(format: "%.0f°C", $0) }, "thermometer.medium")
            statDivider
            stat("Power", m.battery.watts.map { abs($0) < 0.05 ? "0 W" : String(format: "%+.1f W", $0) }, "bolt")
        }
        .padding(.vertical, 12)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var statDivider: some View {
        Rectangle().fill(.primary.opacity(0.08)).frame(width: 1, height: 30)
    }

    private func stat(_ title: String, _ value: String?, _ icon: String) -> some View {
        VStack(spacing: 4) {
            Text(value ?? "–")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 9, weight: .medium))
                Text(title).font(.caption2)
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: messages & footer

    @ViewBuilder private var messages: some View {
        if let app = m.conflictingApp {
            Label("\(app) is running and also controls charging. Quit it to avoid conflicts.",
                  systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(.orange)
        }
        if let err = m.lastError ?? m.helper?.lastError {
            Label(err, systemImage: "xmark.octagon").font(.caption).foregroundStyle(.red)
        }
        if m.helperOutdated {
            Card(spacing: 10) {
                Label("A newer charging helper is included with this version of ChargeManager.",
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Update helper…") { m.installHelper() }
            }
        } else if !m.helperRunning {
            Card(spacing: 10) {
                Text(m.helperInstalled ? "The helper is installed but not responding."
                     : "Install the helper for limits below 80%, discharge, sailing, heat protection, MagSafe LED and Low Power Mode control.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(m.helperInstalled ? "Reinstall helper…" : "Install helper…") { m.installHelper() }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)
            Spacer()
            if m.helperRunning {
                Menu {
                    Text("Charging helper is running")
                    Divider()
                    Button("Uninstall helper…") { m.uninstallHelper() }
                } label: {
                    Image(systemName: "checkmark.shield")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Charging helper")
            }
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit ChargeManager")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    // MARK: bindings

    private func binding<T>(_ kp: WritableKeyPath<HelperConfig, T>) -> Binding<T> {
        Binding(get: { m.config[keyPath: kp] }, set: { v in m.update { $0[keyPath: kp] = v } })
    }

    private func toggle(_ title: String, _ kp: WritableKeyPath<HelperConfig, Bool>, help: String = "") -> some View {
        Toggle(title, isOn: binding(kp)).toggleStyle(.checkbox).help(help)
    }
}

/// Battery level bar with a marker at the charge limit.
struct ChargeBar: View {
    let percent: Int
    let limit: Int?
    let color: Color

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.08))
                Capsule()
                    .fill(color == .secondary ? Color.primary.opacity(0.3) : color.opacity(0.8))
                    .frame(width: max(6, w * CGFloat(percent) / 100))
                if let limit {
                    Capsule()
                        .fill(.primary.opacity(0.55))
                        .frame(width: 2, height: 10)
                        .offset(x: w * CGFloat(limit) / 100 - 1)
                        .help("Limit \(limit)%")
                }
            }
        }
        .frame(height: 6)
        .animation(.easeInOut(duration: 0.3), value: percent)
    }
}
