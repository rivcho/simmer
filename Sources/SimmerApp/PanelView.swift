import SimmerCore
import SwiftUI

/// The menu bar panel: status and the everyday controls. Everything else lives in Settings.
struct PanelView: View {
    @EnvironmentObject var m: ChargeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            limitCard
            if m.isCalibrating { Card { CalibrationStatus(compact: true) } }
            stats
            messages
            footer
        }
        .padding(20)
        .frame(width: 320)
        // Mostly opaque, like system panels (the frosted material underneath only shows faintly).
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.86))
        .clipShape(RoundedRectangle(cornerRadius: StatusPanel.cornerRadius, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
        .tint(.brand)
        .onAppear { m.refresh() }
    }

    // MARK: header

    private var isHot: Bool { m.helper?.reason == ChargePolicy.Reason.hot.rawValue }

    private var stateColor: Color {
        if isHot { return .red }
        if m.adapterCutByHelper { return .orange }
        if m.battery.isCharging || m.battery.isPluggedIn { return .brand }
        return .primary.opacity(0.35)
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
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isHot || m.adapterCutByHelper || m.battery.isPluggedIn ? stateColor : .secondary)
                    .frame(width: 34, height: 34)
                    .background(.primary.opacity(0.06), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.stateText).font(.system(size: 13, weight: .semibold))
                    if let sub = subtitle {
                        Text(sub).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text("\(m.battery.percent)%")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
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
                    Text("Charge limit").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(m.isLimiting ? "\(m.config.limit)%" : "Off")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(m.isLimiting ? Color.primary : .secondary)
                    Toggle("", isOn: Binding(get: { m.isLimiting }, set: { m.setLimiting($0) }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.mini)
                        .padding(.leading, 6)
                }

                if m.helperRunning {
                    Slider(value: Binding(get: { Double(m.config.limit) },
                                          set: { v in
                                              let snapped = Int((v / 5).rounded()) * 5
                                              if snapped != m.config.limit { m.update { $0.limit = snapped } }
                                          }),
                           in: 20...95)
                        .controlSize(.small)
                        .disabled(!m.isLimiting)
                        .opacity(m.isLimiting ? 1 : 0.4)
                } else {
                    Picker("Stop at", selection: Binding(get: { m.isLimiting ? m.config.limit : 80 },
                                                         set: { v in m.update { $0.limit = v } })) {
                        ForEach([80, 85, 90, 95], id: \.self) { Text("\($0)%").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .disabled(!m.isLimiting)
                }

                Text(m.limitDescription).font(.caption).foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button { m.topUp() } label: { Label("Top up", systemImage: "bolt") }
                        .disabled(!m.isLimiting || m.config.topUp || m.isCalibrating)
                        .help("Charge to 100% once; the limit is restored afterwards.")
                    if m.helperRunning {
                        Button { m.dischargeNow() } label: { Label("Discharge", systemImage: "arrow.down") }
                            .disabled(m.config.dischargeNow || m.battery.percent <= m.config.limit || m.isCalibrating)
                            .help("Run on battery while plugged in until the charge drops to the limit.")
                    }
                    if m.config.topUp || m.config.dischargeNow {
                        Button { m.cancelOneShots() } label: { Image(systemName: "xmark") }
                            .fixedSize()
                            .help("Cancel")
                    }
                }
                .buttonStyle(PillButtonStyle())
            }
        }
    }

    // MARK: stats

    private var stats: some View {
        Button { m.openSettings(.health) } label: { statsRow }
            .buttonStyle(.plain)
            .help("Battery health history")
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            stat("Health", (m.maximumCapacity ?? m.battery.healthPercent).map { "\($0)%" })
            stat("Cycles", m.battery.cycleCount.map(String.init))
            stat("Temp", m.temperatureC.map { String(format: "%.0f°", $0) })
            stat("Power", m.battery.watts.map { abs($0) < 0.05 ? "0 W" : String(format: "%+.1f W", $0) })
        }
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
    }

    private func stat(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value ?? "–")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            HelperNotice(text: "A newer charging helper is included with this version.", button: "Update helper…")
        } else if !m.helperRunning {
            HelperNotice(text: m.helperInstalled ? "The charging helper isn't responding."
                         : "Install the helper for limits below 80%, discharge, heat protection and more.",
                         button: m.helperInstalled ? "Reinstall helper…" : "Install helper…")
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Divider().opacity(0.6)
            footerRow
        }
        .padding(.top, 2)
    }

    private var footerRow: some View {
        HStack(spacing: 4) {
            if m.helperRunning {
                Circle().fill(Color.brand).frame(width: 6, height: 6)
                Text("Helper active").font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
            Spacer()
            Button { m.openSettings(.charging) } label: { Image(systemName: "gearshape") }
                .help("Settings…")
                .keyboardShortcut(",", modifiers: .command)
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .help("Quit Simmer")
        }
        .buttonStyle(IconButtonStyle())
        .padding(.bottom, -4)
    }
}

struct HelperNotice: View {
    @EnvironmentObject var m: ChargeModel
    let text: String
    let button: String
    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(button) { m.installHelper() }.controlSize(.small)
        }
    }
}

/// Calibration progress. Compact in the popover, fuller in Settings.
struct CalibrationStatus: View {
    @EnvironmentObject var m: ChargeModel
    var compact = false

    var body: some View {
        let phase = m.calibration?.phase ?? .charging
        let step = min(phase.stepNumber, 3)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(compact ? "Calibrating" : phaseText(phase)).font(.system(size: 13, weight: .semibold))
                if compact { Text(phaseText(phase)).font(.system(size: 12)).foregroundStyle(.secondary) }
                Spacer()
                Text("\(step) of 3").font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: Double(step - 1) + progress(phase), total: 3)
                .progressViewStyle(.linear)
                .tint(.brand)
            if !compact {
                Text("Keep the charger connected. The Mac stays awake until calibration finishes.")
                    .font(.caption).foregroundStyle(.secondary)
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
    private func progress(_ p: CalibrationPhase) -> Double {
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
}
