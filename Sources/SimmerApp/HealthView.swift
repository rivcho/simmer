import SimmerCore
import Charts
import SwiftUI

/// Battery health history: is limiting actually paying off?
struct HealthView: View {
    @EnvironmentObject var m: ChargeModel
    @State private var days: [DailyHealth] = []
    @State private var range: Range = .month
    @State private var hoverCapacity: Date?
    @State private var hoverHigh: Date?
    @State private var hoverHot: Date?

    enum Range: String, CaseIterable, Identifiable {
        case month = "30 days", quarter = "90 days", year = "1 year", all = "All"
        var id: String { rawValue }
        var days: Int? {
            switch self { case .month: 30; case .quarter: 90; case .year: 365; case .all: nil }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                tiles
                projectionCard
                Picker("Range", selection: $range) {
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 300)

                chartCard("Battery capacity", "Maximum capacity, as reported by macOS. Below 80%, Apple recommends a battery service.") {
                    capacityChart
                }
                chartCard("Time above 90% charge", "Hours per day while the Mac was awake. High charge is the main cause of battery wear.") {
                    hoursChart(\.above90, color: .brand, hover: $hoverHigh)
                }
                chartCard("Time with a hot battery", "Hours per day at \(Int(HealthRecorder.hotThreshold)) °C or more. Heat speeds up wear, especially at high charge.") {
                    hoursChart(\.hot, color: .orange, hover: $hoverHot)
                }
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .task {
            while !Task.isCancelled {
                days = HealthHistory.load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // MARK: data

    private var visible: [DailyHealth] {
        guard let n = range.days, let cutoff = Calendar.current.date(byAdding: .day, value: -n, to: Date()) else { return days }
        return days.filter { ($0.day ?? .distantPast) >= cutoff }
    }

    /// X range: the selected window (or all data), at least a week, so a few days of data don't
    /// stretch across the whole chart and the axis shows real dates.
    private var xDomain: ClosedRange<Date> {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: today)!
        let window = range.days ?? max(7, (days.first?.day).map { cal.dateComponents([.day], from: $0, to: today).day ?? 0 } ?? 7)
        let start = cal.date(byAdding: .day, value: -max(6, window - 1), to: today)!
        return start...end
    }

    private var lastWeek: [DailyHealth] { Array(days.suffix(7)).filter { $0.tracked > 0 } }

    private var weekAverageCharge: Double? {
        let t = lastWeek.map(\.tracked).reduce(0, +)
        return t > 0 ? lastWeek.map(\.socSeconds).reduce(0, +) / t : nil
    }

    private var weekHoursAbove90: Double? {
        lastWeek.isEmpty ? nil : lastWeek.map(\.above90).reduce(0, +) / 3600 / Double(lastWeek.count)
    }

    // MARK: tiles

    private var tiles: some View {
        HStack(spacing: 10) {
            tile("Capacity", (m.maximumCapacity ?? m.battery.healthPercent).map { "\($0)%" }, "Maximum")
            tile("Cycles", m.battery.cycleCount.map(String.init), "Total")
            tile("Avg charge", weekAverageCharge.map { String(format: "%.0f%%", $0) }, "7-day average")
            tile("Above 90%", weekHoursAbove90.map { String(format: "%.1f h", $0) }, "Per day, 7 days")
        }
    }

    private func tile(_ title: String, _ value: String?, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Text(value ?? "–").font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: projection

    private var projectionCard: some View {
        let p = HealthHistory.projection(days)
        let tracked = days.compactMap(\.day)
        let span = tracked.first.map { Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0 } ?? 0
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "chart.line.downtrend.xyaxis")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.brand)
                .frame(width: 30, height: 30)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                if let p {
                    if let years = p.yearsUntil80 {
                        Text("About \(yearsText(years)) until 80% capacity").font(.system(size: 13, weight: .semibold))
                        Text(String(format: "Losing about %.1f%% of capacity per year at your current usage.", -p.percentPerYear))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        Text("No measurable capacity loss").font(.system(size: 13, weight: .semibold))
                        Text("Capacity has held steady over the tracked period.").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Building your battery's history").font(.system(size: 13, weight: .semibold))
                    Text("A lifespan projection appears after \(HealthHistory.minimumDaysForProjection) days of data (\(max(0, HealthHistory.minimumDaysForProjection - span)) to go). Daily usage is already being recorded.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func yearsText(_ y: Double) -> String {
        if y > 10 { return "10+ years" }
        if y < 1 { return "\(max(1, Int((y * 12).rounded()))) months" }
        return String(format: "%.1f years", y)
    }

    // MARK: charts

    private func chartCard<C: View>(_ title: String, _ subtitle: String, @ViewBuilder _ chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if visible.isEmpty {
                Text("No data yet").font(.system(size: 12)).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                chart().frame(height: 150)
            }
        }
        .padding(14)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var capacityPoints: [(Date, Double)] {
        visible.compactMap { d in d.day.flatMap { day in d.capacityPercent.map { (day, $0) } } }
    }

    private var capacityChart: some View {
        let pts = capacityPoints
        let lo = min(80, (pts.map(\.1).min() ?? 90) - 2)
        let hovered = hoverCapacity.flatMap { h in pts.min { abs($0.0.timeIntervalSince(h)) < abs($1.0.timeIntervalSince(h)) } }
        return Chart {
            RuleMark(y: .value("End of life", 80))
                .foregroundStyle(Color.gray.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, alignment: .trailing) {
                    Text("Service recommended").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            ForEach(pts, id: \.0) { p in
                LineMark(x: .value("Day", p.0, unit: .day), y: .value("Capacity", p.1))
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .interpolationMethod(.monotone)
                if pts.count <= 14 {
                    PointMark(x: .value("Day", p.0, unit: .day), y: .value("Capacity", p.1))
                        .foregroundStyle(Color.brand).symbolSize(40)
                }
            }
            if let h = hovered {
                RuleMark(x: .value("Day", h.0, unit: .day))
                    .foregroundStyle(Color.gray.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        tooltip(h.0, String(format: "%.1f%%", h.1))
                    }
                PointMark(x: .value("Day", h.0, unit: .day), y: .value("Capacity", h.1))
                    .foregroundStyle(Color.brand).symbolSize(70)
            }
        }
        .chartYScale(domain: lo...100)
        .chartXScale(domain: xDomain)
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
            AxisGridLine().foregroundStyle(.primary.opacity(0.08))
            AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))%") } }
        } }
        .chartXAxis { dayAxis }
        .chartXSelection(value: $hoverCapacity)
    }

    private func hoursChart(_ kp: KeyPath<DailyHealth, Double>, color: Color, hover: Binding<Date?>) -> some View {
        let pts = visible.compactMap { d in d.day.map { ($0, d[keyPath: kp] / 3600) } }
        let hovered = hover.wrappedValue.flatMap { h in pts.first { Calendar.current.isDate($0.0, inSameDayAs: h) } }
        let top = max(2, (pts.map(\.1).max() ?? 0) * 1.15)
        return Chart {
            ForEach(pts, id: \.0) { p in
                BarMark(x: .value("Day", p.0, unit: .day), y: .value("Hours", p.1), width: .ratio(0.7))
                    .foregroundStyle(color.opacity(hovered == nil || hovered?.0 == p.0 ? 0.85 : 0.35))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            if let h = hovered {
                RuleMark(x: .value("Day", h.0, unit: .day))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        tooltip(h.0, String(format: "%.1f h", h.1))
                    }
            }
        }
        .chartYScale(domain: 0...top)
        .chartXScale(domain: xDomain)
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
            AxisGridLine().foregroundStyle(.primary.opacity(0.08))
            AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d)) h") } }
        } }
        .chartXAxis { dayAxis }
        .chartXSelection(value: hover)
    }

    private var dayAxis: some AxisContent {
        let span = Calendar.current.dateComponents([.day], from: xDomain.lowerBound, to: xDomain.upperBound).day ?? 7
        return AxisMarks(values: .stride(by: .day, count: max(1, span / 5))) { _ in
            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
        }
    }

    private func tooltip(_ day: Date, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
    }

    private var footnote: some View {
        Group {
            if let first = days.first?.day {
                Text("Recording since \(first.formatted(date: .abbreviated, time: .omitted)). Time is counted only while the Mac is awake; capacity is read daily from the battery.")
            } else {
                Text("The charging helper records battery usage in the background. Data appears here within a few minutes.")
            }
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
    }
}
