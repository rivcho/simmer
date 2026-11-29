import ChargeCore
import SwiftUI

struct ScheduleList: View {
    @EnvironmentObject var m: ChargeModel
    @State private var editing: ScheduleRule?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if m.rules.isEmpty && editing == nil {
                Text("Run actions at set times, e.g. top up to 100% on Friday mornings before a trip.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(m.rules) { rule in
                if editing?.id == rule.id {
                    ScheduleEditor(rule: rule, onSave: { m.saveRule($0); editing = nil }, onCancel: { editing = nil })
                } else {
                    row(rule)
                }
            }
            if let new = editing, !m.rules.contains(where: { $0.id == new.id }) {
                ScheduleEditor(rule: new, onSave: { m.saveRule($0); editing = nil }, onCancel: { editing = nil })
            } else if editing == nil {
                Button { editing = ScheduleRule() } label: { Label("Add rule", systemImage: "plus") }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func row(_ rule: ScheduleRule) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { rule.enabled }, set: { m.setRule(rule.id, enabled: $0) }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: "%02d:%02d", rule.hour, rule.minute))
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                Text("\(rule.daysDescription) · \(rule.actionDescription)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .opacity(rule.enabled ? 1 : 0.5)
            Spacer()
            Button { editing = rule } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless).help("Edit")
            Button { m.deleteRule(rule.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).help("Delete")
        }
        .foregroundStyle(.primary)
    }
}

struct ScheduleEditor: View {
    @State var rule: ScheduleRule
    var onSave: (ScheduleRule) -> Void
    var onCancel: () -> Void

    private let order = [2, 3, 4, 5, 6, 7, 1]   // Monday first

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(order, id: \.self) { day in
                    let on = rule.weekdays.contains(day)
                    Button {
                        if on { rule.weekdays.remove(day) } else { rule.weekdays.insert(day) }
                    } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .background(on ? Color.accentColor : Color.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field)
                Picker("Action", selection: $rule.action) {
                    ForEach(ScheduleAction.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
            }
            if rule.action == .setLimit {
                Stepper("Limit: \(rule.limit)%", value: $rule.limit, in: 20...100, step: 5)
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") { onSave(rule) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(rule.weekdays.isEmpty)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: rule.hour, minute: rule.minute, second: 0, of: Date()) ?? Date() },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                rule.hour = c.hour ?? 8; rule.minute = c.minute ?? 0
            })
    }
}
