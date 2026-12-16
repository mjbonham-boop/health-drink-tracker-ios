import SwiftUI
import Charts
import TrackerCore
import UniformTypeIdentifiers

private struct TrendsPDFDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct TrendsView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var range = 0
    @State private var showingScatter = false
    @State private var xAxis: ScatterAxis = .drinks
    @State private var yAxis: ScatterAxis = .metric(.appleSleepScore)
    @State private var exporting = false
    @State private var preparingPDF = false
    @State private var pdfDocument = TrendsPDFDocument(data: Data())
    private var earliestKey: String? {
        guard range > 0 else { return nil }
        let earliest = store.calendar.date(byAdding: .day, value: -(range - 1), to: Date())!
        return DayKey.string(for: earliest, timeZone: store.timeZone)
    }
    private var entries: [DailyEntry] {
        guard let key = earliestKey else { return store.archive.entries }
        return store.archive.entries.filter { $0.dayKey >= key }
    }
    private var health: [HealthDay] {
        guard let key = earliestKey else { return store.archive.health }
        return store.archive.health.filter { $0.dayKey >= key }
    }
    private var rangeTitle: String { range == 0 ? "All time" : "Last \(range) calendar days (including today)" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Your patterns").font(.largeTitle.bold())
                Text("Compare drinking groups or explore two measurements together.").foregroundStyle(.secondary)
                Picker("Date range", selection: $range) {
                    Text("All time").tag(0); Text("90 days").tag(90); Text("30 days").tag(30)
                }.pickerStyle(.segmented)
                Picker("Chart type", selection: $showingScatter) {
                    Text("Bar comparisons").tag(false)
                    Text("XY scatter").tag(true)
                }.pickerStyle(.segmented)
                if showingScatter {
                    ScatterCard(xAxis: $xAxis, yAxis: $yAxis, entries: entries, health: health)
                } else {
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
                        ComparisonCard(metric: metric, comparison: Comparison.compare(metric: metric, entries: entries, health: health))
                    }
                  }
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Button(action: exportPDF) {
                            Label(preparingPDF ? "Preparing PDF…" : "Export PDF report", systemImage: "doc.richtext")
                        }
                        .disabled(preparingPDF || (entries.isEmpty && health.isEmpty))
                        Text("Includes all bar comparisons and the selected XY chart for this date range. Contains health summaries; excludes your notes. Save or share only where you choose.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding()
        }.background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: exportPDF) { Label("Export PDF", systemImage: "square.and.arrow.up") }
                    .disabled(preparingPDF || (entries.isEmpty && health.isEmpty))
            }
        }
        .fileExporter(isPresented: $exporting, document: pdfDocument, contentType: .pdf,
                      defaultFilename: "daily-balance-report-\(DayKey.string(for: Date(), timeZone: store.timeZone))") { result in
            if case .failure = result { store.errorMessage = "The PDF report could not be saved." }
        }
    }
    private func exportPDF() {
        guard !preparingPDF else { return }
        preparingPDF = true
        Task { @MainActor in
            defer { preparingPDF = false }
            do {
                pdfDocument = TrendsPDFDocument(data: try TrendsPDFReport.make(
                    entries: entries, health: health, x: xAxis, y: yAxis,
                    rangeTitle: rangeTitle, timeZoneID: store.archive.timeZoneID))
                exporting = true
            } catch { store.errorMessage = "Could not prepare the PDF report. Your records are unchanged." }
        }
    }
}

private struct ScatterCard: View {
    @Binding var xAxis: ScatterAxis
    @Binding var yAxis: ScatterAxis
    let entries: [DailyEntry]
    let health: [HealthDay]
    private var analysis: ScatterAnalysis { ScatterAnalysis(x: xAxis, y: yAxis, entries: entries, health: health) }
    var body: some View {
        let result = analysis
        VStack(alignment: .leading, spacing: 16) {
            Text("XY scatter plot").font(.headline)
            Picker("Horizontal axis (X)", selection: $xAxis) {
                ForEach(ScatterAxis.allCases) { axis in Text(axis.title).tag(axis) }
            }.pickerStyle(.menu)
            Picker("Vertical axis (Y)", selection: $yAxis) {
                ForEach(ScatterAxis.allCases.filter { $0 != xAxis }) { axis in Text(axis.title).tag(axis) }
            }.pickerStyle(.menu)
            if result.points.isEmpty {
                ContentUnavailableView("No matching observations", systemImage: "chart.xyaxis.line",
                    description: Text("Choose measurements recorded on the same date, or try a longer date range. Blank values are excluded."))
            } else {
                Chart(result.points) { point in
                    PointMark(x: .value(xAxis.title, point.x), y: .value(yAxis.title, point.y))
                        .foregroundStyle(Color.teal.opacity(0.7)).symbolSize(48)
                        .accessibilityLabel(point.dayKey)
                        .accessibilityValue("\(xAxis.title): \(point.x.formatted()) \(xAxis.unit); \(yAxis.title): \(point.y.formatted()) \(yAxis.unit)")
                }
                .chartXScale(domain: domain(result.points.map(\.x)))
                .chartYScale(domain: domain(result.points.map(\.y)))
                .chartXAxisLabel("\(xAxis.title) (\(xAxis.unit))")
                .chartYAxisLabel("\(yAxis.title) (\(yAxis.unit))")
                .frame(height: 280)
                Text("\(result.points.count) paired dates · \(correlationText(result.correlation))")
                    .font(.subheadline.monospacedDigit())
                DisclosureGroup("View paired observations") {
                    ForEach(result.points) { point in
                        HStack {
                            Text(point.dayKey)
                            Spacer()
                            Text("X \(point.x, specifier: "%.1f") · Y \(point.y, specifier: "%.1f")")
                                .monospacedDigit()
                        }.font(.caption).padding(.vertical, 3)
                    }
                }
            }
            Text("Each dot is one date; identical values can overlap. Drinks describe the preceding evening. Sleep and device scores use the waking date. Apple daily HRV, resting heart rate, exercise and breathing rate use that calendar day.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Pearson r measures a straight-line association from −1 to +1. It needs at least 3 paired dates and variation in both measurements. It does not establish cause; small samples and outliers can be misleading.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding().background(.background, in: RoundedRectangle(cornerRadius: 18))
        .onChange(of: xAxis) { _, newAxis in
            if yAxis == newAxis { yAxis = newAxis == .drinks ? .metric(.appleSleepScore) : .drinks }
        }
    }
    private func correlationText(_ value: Double?) -> String {
        value.map { String(format: "Pearson r = %.2f", $0) } ?? "Pearson r unavailable"
    }
    private func domain(_ values: [Double]) -> ClosedRange<Double> {
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let padding = max((high / 2 - low / 2) * 0.16, max(abs(low), abs(high)) * 0.01, 0.5)
        let lower = low - padding
        let upper = high + padding
        return (lower.isFinite ? lower : -Double.greatestFiniteMagnitude)...(upper.isFinite ? upper : Double.greatestFiniteMagnitude)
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
