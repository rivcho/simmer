import SimmerCore
import SwiftUI

/// Settings window: custom sidebar (brand-green selection) + grouped form, laid out like System Settings.
struct SettingsView: View {
    @EnvironmentObject var m: ChargeModel
    private var page: Page { m.settingsPage }

    enum Page: String, CaseIterable, Identifiable {
        case health = "Battery Health", charging = "Charging", protection = "Protection", power = "Power & MagSafe",
             calibration = "Calibration", schedule = "Schedule", general = "General"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .health: "heart.fill"
            case .charging: "bolt.fill"
            case .protection: "thermometer.medium"
            case .power: "powerplug.fill"
            case .calibration: "scope"
            case .schedule: "calendar"
            case .general: "gearshape.fill"
            }
        }
        var needsHelper: Bool { self != .general && self != .schedule }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text(page.rawValue)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(height: 52)                 // same height as the toolbar row with the window buttons
                    .padding(.horizontal, 30)
                Group {
                    if page.needsHelper && !m.helperRunning { helperRequired } else { detail }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()          // scrolled content must not slide up under the title
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
        .tint(.brand)
        .frame(minWidth: 660, minHeight: 460)
    }

    // MARK: sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Page.allCases) { p in
                let selected = p == page
                Button { m.settingsPage = p } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.icon)
                            .symbolRenderingMode(.monochrome)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(selected ? Color.white : .secondary)
                            .frame(width: 22, height: 22)
                            .background(selected ? Color.brand : Color.primary.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(p.rawValue)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(selected ? Color.primary.opacity(0.07) : .clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 60)          // clear the window buttons
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(SidebarMaterial().ignoresSafeArea())
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .health: HealthView()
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
                note("Automatic discharge drains the battery to the limit whenever you plug in above it. With the lid closed, discharging pauses unless allowed, so the Mac doesn't sleep or lose external displays.")
            }
            Section {
                stepperRow("Sailing range", "\(m.config.sailingRange)%", binding(\.sailingRange), 1...20)
            } header: { Text("Sailing") } footer: {
                note("For limits macOS can't hold exactly (below 80% or between steps), the battery drifts down this far below the limit before charging again.")
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var protection: some View {
        Form {
            Section {
                Toggle("Heat protection", isOn: binding(\.heatProtection))
                if m.config.heatProtection {
                    stepperRow("Pause charging above", "\(Int(m.config.heatThresholdC)) °C", binding(\.heatThresholdC), 25...50)
                }
                if let t = m.temperatureC {
                    LabeledContent("Battery temperature") {
                        Text(String(format: "%.1f °C", t)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Heat") } footer: {
                note("Charging resumes once the battery is 2 °C below the threshold.")
            }
            Section {
                Toggle("Stop charging while sleeping", isOn: binding(\.stopChargingWhenSleeping))
            } header: { Text("Sleep") } footer: {
                note("The Mac runs on battery during sleep, so the charge slowly drops overnight. When off, macOS's own limit still applies while asleep.")
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var power: some View {
        Form {
            Section {
                Toggle("Control MagSafe LED", isOn: binding(\.controlMagSafeLED))
            } header: { Text("MagSafe") } footer: {
                note("Amber while charging, green while holding or discharging.")
            }
            Section {
                Picker("Low Power Mode", selection: binding(\.lowPowerMode)) {
                    Text("Don't change").tag(LowPowerPolicy.unmanaged)
                    Text("On battery").tag(LowPowerPolicy.onBattery)
                    Text("Below threshold").tag(LowPowerPolicy.belowThreshold)
                }
                if m.config.lowPowerMode == .belowThreshold {
                    stepperRow("Turn on below", "\(m.config.lowPowerThreshold)%", binding(\.lowPowerThreshold), 5...80, step: 5)
                }
            } header: { Text("Energy") }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var calibration: some View {
        Form {
            Section {
                if m.isCalibrating {
                    CalibrationStatus()
                    LabeledContent("Calibration in progress") {
                        Button("Cancel", role: .destructive) { m.cancelCalibration() }
                    }
                } else {
                    row(title: "Calibrate battery", subtitle: "Last calibrated: \(lastCalibrated)") {
                        Button("Start") { m.startCalibration() }
                    }
                }
            } footer: {
                note("Charges to 100%, rests for \(m.config.calibrationHoldMinutes) minutes, drains to \(m.config.calibrationDischargeTo)%, then returns to your limit. Recalibrates the battery gauge; takes a few hours. Best done every one to two months.")
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var schedule: some View {
        Form {
            Section {
                ScheduleList()
            } footer: {
                note("Missed runs (Mac asleep or off) still happen when it wakes, if less than 6 hours late. Discharge and calibration need the helper.")
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var general: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                Toggle("Notifications", isOn: $m.notificationsEnabled)
            } header: { Text("App") } footer: {
                note("Notifies you when the limit is reached, when charging pauses because the battery is hot, and when a top-up, discharge or calibration finishes.")
            }
            Section {
                row(title: helperStatus, subtitle: "Controls charging at the hardware level",
                    dot: m.helperRunning ? Color.brand : .orange) {
                    if !m.helperRunning || m.helperOutdated {
                        Button(m.helperInstalled ? "Update…" : "Install…") { m.installHelper() }
                    }
                    if m.helperInstalled {
                        Button("Uninstall…", role: .destructive) { m.uninstallHelper() }
                    }
                }
            } header: { Text("Charging helper") }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var helperRequired: some View {
        ContentUnavailableView {
            Label("Charging helper required", systemImage: "lock.shield")
        } description: {
            Text("These settings need the Simmer helper, which controls charging at the hardware level.")
        } actions: {
            Button(m.helperInstalled ? "Reinstall helper…" : "Install helper…") { m.installHelper() }
        }
    }

    // MARK: building blocks

    private var helperStatus: String {
        if m.helperRunning { return m.helperOutdated ? "Running, update available" : "Running" }
        return m.helperInstalled ? "Not responding" : "Not installed"
    }

    private var lastCalibrated: String {
        guard let d = m.helper?.lastCalibrated else { return "never" }
        return d.formatted(.relative(presentation: .named))
    }

    /// Two-line row with trailing controls, vertically centred.
    private func row<C: View>(title: String, subtitle: String, dot: Color? = nil,
                              @ViewBuilder controls: () -> C) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                    Text(title)
                }
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 8) { controls() }
        }
    }

    /// Section footnote: small, secondary, leading-aligned.
    private func note(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Label on the left, value + stepper on the right.
    private func stepperRow<V: Strideable>(_ title: String, _ value: String, _ b: Binding<V>,
                                           _ range: ClosedRange<V>, step: V.Stride = 1) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(value).monospacedDigit().foregroundStyle(.secondary)
                Stepper("", value: b, in: range, step: step).labelsHidden()
            }
        }
    }

    private func binding<T>(_ kp: WritableKeyPath<HelperConfig, T>) -> Binding<T> {
        Binding(get: { m.config[keyPath: kp] }, set: { v in m.update { $0[keyPath: kp] = v } })
    }
}

/// Translucent sidebar background, like Finder and System Settings.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
