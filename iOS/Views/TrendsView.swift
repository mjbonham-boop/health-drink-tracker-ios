import SwiftUI
import Charts
import TrackerCore

struct TrendsView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var range = 0
    private var entries: [DailyEntry] {
        guard range > 0 else { return store.archive.entries }
        let earliest = store.calendar.date(byAdding: .day, value: -(range - 1), to: Date())!
        let key = DayKey.string(for: earliest, timeZone: store.timeZone)
        return store.archive.entries.filter { $0.dayKey >= key }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Your patterns").font(.largeTitle.bold())
                Text("Compare mornings after 0 drinks with mornings after any drinking.").foregroundStyle(.secondary)
                Picker("Date range", selection: $range) {
                    Text("All time").tag(0); Text("90 days").tag(90); Text("30 days").tag(30)
                }.pickerStyle(.segmented)
                GroupBox {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Bars = average · whiskers = ±1 SD").font(.subheadline.bold())
                        Text("SD shows day-to-day variation, not confidence in a difference. Missing entries are excluded. Every metric has its own observation count.")
                        Text("Patterns are associations. Changes in exercise, medication, stress, or time can also explain differences.")
                    }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                }
                if entries.allSatisfy({ $0.drinks == nil }) {
                    ContentUnavailableView("Start with a check-in", systemImage: "chart.bar", description: Text("Record the previous evening's drinks and at least one measurement to see your comparisons."))
                } else {
                    ForEach(Metric.allCases) { metric in
                        ComparisonCard(metric: metric, comparison: Comparison.compare(metric: metric, entries: entries, health: store.archive.health))
                    }
                }
            }.padding()
        }.background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ComparisonCard: View {
    let metric: Metric
    let comparison: Comparison
    private struct Bar: Identifiable {
        let name: String
        let stats: Stats
        var id: String { name }
    }
    private var bars: [Bar] { [Bar(name: "0 drinks", stats: comparison.zero), Bar(name: ">0 drinks", stats: comparison.drinking)] }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(metric.title).font(.headline); Spacer(); Text(metric.unit).font(.caption).foregroundStyle(.secondary) }
            if bars.contains(where: { $0.stats.mean != nil }) {
                Chart(bars) { bar in
                    if let mean = bar.stats.mean {
                        BarMark(x: .value("Previous evening", bar.name), y: .value(metric.title, mean), width: .ratio(0.55))
                            .foregroundStyle(by: .value("Group", bar.name))
                        if let sd = bar.stats.standardDeviation {
                            RuleMark(x: .value("Previous evening", bar.name), yStart: .value("Mean minus SD", mean - sd), yEnd: .value("Mean plus SD", mean + sd))
                                .foregroundStyle(Color.primary).lineStyle(StrokeStyle(lineWidth: 2))
                            PointMark(x: .value("Previous evening", bar.name), y: .value("Lower SD", mean - sd)).symbol(.square).symbolSize(16).foregroundStyle(Color.primary)
                            PointMark(x: .value("Previous evening", bar.name), y: .value("Upper SD", mean + sd)).symbol(.square).symbolSize(16).foregroundStyle(Color.primary)
                        }
                    }
                }
                .chartXScale(domain: ["0 drinks", ">0 drinks"])
                .chartForegroundStyleScale(["0 drinks": Color.teal, ">0 drinks": Color.orange])
                .chartLegend(.hidden)
                .frame(height: 170)
                .accessibilityLabel("\(metric.title) comparison. \(description(bars[0])). \(description(bars[1])).")
            } else { Text("No paired observations yet.").font(.subheadline).foregroundStyle(.secondary) }
            HStack(alignment: .top) {
                ForEach(bars) { bar in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(bar.name).font(.caption.bold())
                        Text(summary(bar.stats)).font(.subheadline.monospacedDigit())
                        Text("n = \(bar.stats.count)").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if comparison.zero.count == 0 || comparison.drinking.count == 0 {
                Text("Both groups need observations for a comparison.").font(.caption).foregroundStyle(.secondary)
            } else if comparison.zero.count < 5 || comparison.drinking.count < 5 {
                Text("Small sample: interpret this comparison cautiously.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding().background(.background, in: RoundedRectangle(cornerRadius: 18))
    }
    private func summary(_ stats: Stats) -> String {
        guard let mean = stats.mean else { return "Not available" }
        let value = String(format: "%.1f", mean)
        return stats.standardDeviation.map { value + String(format: " ± %.1f", $0) } ?? value + " · SD unavailable"
    }
    private func description(_ bar: Bar) -> String { "\(bar.name): \(summary(bar.stats)), \(bar.stats.count) observations" }
}
