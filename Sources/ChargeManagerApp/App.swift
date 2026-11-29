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
    @EnvironmentObject var model: ChargeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            limitSection
            Divider()
            details
            if let app = model.conflictingApp {
                Label("\(app) is running and also controls the charge limit. Quit it to avoid conflicts.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let err = model.lastError {
                Label(err, systemImage: "xmark.octagon.fill").font(.caption).foregroundStyle(.red)
            }
            Divider()
            HStack {
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin },
                                                        set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .font(.callout)
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(model.battery.percent)%").font(.system(size: 34, weight: .semibold, design: .rounded))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.stateText).font(.headline)
                if let m = model.battery.minutesRemaining {
                    Text("\(m / 60)h \(m % 60)m \(model.battery.isCharging ? "to full" : "remaining")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    @ViewBuilder private var limitSection: some View {
        if !model.supported {
            Text("This Mac doesn't support the macOS charge limit (needs Apple Silicon and macOS 26 or later).")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            Toggle(isOn: Binding(get: { model.limit != nil },
                                 set: { model.setLimit($0 ? model.preferredLimit : nil) })) {
                Text("Limit charging").font(.headline)
            }
            .toggleStyle(.switch)

            Picker("Stop at", selection: Binding(get: { model.limit ?? model.preferredLimit },
                                                 set: { model.setLimit($0) })) {
                ForEach([80, 85, 90, 95], id: \.self) { Text("\($0)%").tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.limit == nil)

            Button {
                model.chargeToFull()
            } label: {
                Label("Charge to 100% once", systemImage: "bolt.fill")
            }
            .disabled(model.limit == nil)
            .help("Temporarily lifts the limit; macOS restores it afterwards.")
        }
    }

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            if let h = model.battery.healthPercent { row("Health", "\(h)%") }
            if let c = model.battery.cycleCount { row("Cycles", "\(c)") }
            if let w = model.battery.watts { row("Battery power", String(format: "%+.1f W", w)) }
            row("Power source", model.battery.isPluggedIn ? "Adapter" : "Battery")
        }
        .font(.callout)
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).monospacedDigit()
        }
    }
}
