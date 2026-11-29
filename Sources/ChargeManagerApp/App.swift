import ChargeCore
import Combine
import SwiftUI

@main
struct ChargeManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { Settings { EmptyView() } }
}

/// Status item + NSPopover. Unlike MenuBarExtra's window, a popover stays anchored to the
/// menu bar icon when its content grows or shrinks (e.g. expanding/collapsing sections).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = ChargeModel()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var observer: AnyCancellable?

    func applicationDidFinishLaunching(_ note: Notification) {
        let host = NSHostingController(rootView: PanelView().environmentObject(model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageOnly
        updateButton()
        observer = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateButton() }
    }

    private func updateButton() {
        guard let b = item.button else { return }
        let image = NSImage(systemSymbolName: model.menuBarSymbol, accessibilityDescription: "Battery")
        image?.isTemplate = true
        b.image = image
        b.title = ""
        b.toolTip = "ChargeManager · \(model.battery.percent)% · \(model.stateText)"
    }

    @objc private func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let b = item.button {
            model.refresh()
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

/// A rounded module, like Control Center tiles.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.06)))
    }
}

struct PanelView: View {
    @EnvironmentObject var m: ChargeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            limitCard
            if m.helperRunning { featuresCard }
            stats
            messages
            footer
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { m.refresh() }
    }

    // MARK: header

    private var stateColor: Color {
        if m.helper?.reason == ChargePolicy.Reason.hot.rawValue { return .red }
        if m.adapterCutByHelper { return .orange }
        if m.battery.isCharging { return .green }
        return m.battery.isPluggedIn ? .blue : .secondary
    }

    private var stateIcon: String {
        if m.adapterCutByHelper { return "arrow.down.circle.fill" }
        if m.battery.isCharging { return "bolt.fill" }
        return m.battery.isPluggedIn ? "powerplug.fill" : "battery.75percent"
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(m.battery.percent)%")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 1) {
                    Label(m.stateText, systemImage: stateIcon)
                        .font(.headline)
                        .foregroundStyle(stateColor)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            ChargeBar(percent: m.battery.percent, limit: m.isLimiting ? m.config.limit : nil, color: stateColor)
        }
        .padding(.horizontal, 2)
    }

    private var subtitle: String {
        if m.adapterCutByHelper { return "Plugged in · running on battery" }
        if let mins = m.battery.minutesRemaining {
            return "\(mins / 60)h \(mins % 60)m \(m.battery.isCharging ? "to full" : "remaining")"
        }
        return m.battery.isPluggedIn ? "On adapter power" : "On battery"
    }

    // MARK: limit

    @ViewBuilder private var limitCard: some View {
        Card {
            if !m.supported {
                Text("This Mac doesn't support the macOS charge limit (needs Apple Silicon and macOS 26 or later).")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Charge limit").font(.headline)
                    Spacer()
                    Toggle("", isOn: Binding(get: { m.isLimiting }, set: { m.setLimiting($0) }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                }

                if m.helperRunning {
                    HStack(spacing: 10) {
                        Slider(value: Binding(get: { Double(m.config.limit) },
                                              set: { v in
                                                  let snapped = Int((v / 5).rounded()) * 5
                                                  if snapped != m.config.limit { m.update { $0.limit = snapped } }
                                              }),
                               in: 20...95)
                        Text("\(m.config.limit)%")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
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

                HStack(spacing: 8) {
                    Button { m.topUp() } label: {
                        Label("Top up", systemImage: "bolt.fill").frame(maxWidth: .infinity)
                    }
                    .disabled(!m.isLimiting || m.config.topUp)
                    .help("Charge to 100% once; the limit is restored afterwards.")

                    if m.helperRunning {
                        Button { m.dischargeNow() } label: {
                            Label("Discharge", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                        }
                        .disabled(m.config.dischargeNow || m.battery.percent <= m.config.limit)
                        .help("Run on battery while plugged in until the charge drops to the limit.")
                    }
                    if m.config.topUp || m.config.dischargeNow {
                        Button("Cancel") { m.cancelOneShots() }
                    }
                }
                .controlSize(.large)
            }
        }
    }

    // MARK: features

    private var featuresCard: some View {
        Card {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 7) {
                    toggle("Automatic discharge to limit", \.autoDischarge,
                           help: "When plugged in above the limit, drain down to it.")
                    toggle("Discharge with lid closed", \.dischargeInClamshell,
                           help: "Off: discharging pauses in clamshell mode so the Mac doesn't sleep or lose external displays.")
                    toggle("Keep awake while discharging", \.preventSleepWhileDischarging)
                    Stepper("Sailing range: \(m.config.sailingRange)%", value: binding(\.sailingRange), in: 1...20)
                        .help("For limits macOS can't hold exactly, let the charge drift this far below the limit before recharging.")
                }
                .padding(.top, 6)
            } label: { sectionLabel("Discharge & sailing", "arrow.triangle.2.circlepath") }

            Divider().opacity(0.5)

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 7) {
                    toggle("Heat protection", \.heatProtection, help: "Pause charging while the battery is hot.")
                    if m.config.heatProtection {
                        Stepper("Pause above \(Int(m.config.heatThresholdC)) °C",
                                value: binding(\.heatThresholdC), in: 25...50, step: 1)
                            .padding(.leading, 20)
                    }
                    toggle("Stop charging while sleeping", \.stopChargingWhenSleeping,
                           help: "Runs on battery during sleep, so the charge slowly drops overnight.")
                }
                .padding(.top, 6)
            } label: { sectionLabel("Protection", "thermometer.medium") }

            Divider().opacity(0.5)

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 7) {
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
                .padding(.top, 6)
            } label: { sectionLabel("MagSafe & power", "powerplug") }
        }
        .font(.callout)
    }

    private func sectionLabel(_ title: String, _ icon: String) -> some View {
        Label {
            Text(title).fontWeight(.medium)
        } icon: {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
        }
    }

    // MARK: stats

    private var stats: some View {
        HStack(spacing: 8) {
            stat("Health", (m.maximumCapacity ?? m.battery.healthPercent).map { "\($0)%" }, "heart.fill", .pink)
            stat("Cycles", m.battery.cycleCount.map(String.init), "arrow.clockwise", .blue)
            stat("Temp", m.temperatureC.map { String(format: "%.0f°", $0) }, "thermometer.medium", .orange)
            stat("Power", m.battery.watts.map { abs($0) < 0.05 ? "0 W" : String(format: "%+.1f W", $0) }, "bolt.fill", .green)
        }
    }

    private func stat(_ title: String, _ value: String?, _ icon: String, _ tint: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.caption).foregroundStyle(tint)
            Text(value ?? "–").font(.system(.callout, design: .rounded).weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: messages & footer

    @ViewBuilder private var messages: some View {
        if let app = m.conflictingApp {
            Label("\(app) is running and also controls charging. Quit it to avoid conflicts.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
        }
        if let err = m.lastError ?? m.helper?.lastError {
            Label(err, systemImage: "xmark.octagon.fill").font(.caption).foregroundStyle(.red)
        }
        if !m.helperRunning {
            Card {
                Text(m.helperInstalled ? "The helper is installed but not responding."
                     : "Install the helper for limits below 80%, discharge, sailing, heat protection, MagSafe LED and Low Power Mode control.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(m.helperInstalled ? "Reinstall helper…" : "Install helper…") { m.installHelper() }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)
            Spacer()
            if m.helperRunning {
                Menu {
                    Button("Uninstall helper…") { m.uninstallHelper() }
                } label: {
                    Label("Helper", systemImage: "checkmark.shield.fill")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .foregroundStyle(.secondary)
                .help("The charging helper is running")
            }
            Button("Quit") { NSApp.terminate(nil) }
        }
        .font(.callout)
        .padding(.horizontal, 2)
        .padding(.top, 2)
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
                    .fill(color == .secondary ? Color.primary.opacity(0.35) : color.opacity(0.85))
                    .frame(width: max(8, w * CGFloat(percent) / 100))
                if let limit {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.primary.opacity(0.7))
                        .frame(width: 2, height: 12)
                        .offset(x: w * CGFloat(limit) / 100 - 1)
                        .help("Limit \(limit)%")
                }
            }
        }
        .frame(height: 8)
        .animation(.easeInOut(duration: 0.3), value: percent)
    }
}
