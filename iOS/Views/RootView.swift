import SwiftUI
import TrackerCore

struct RootView: View {
    @EnvironmentObject private var store: TrackerStore
    var body: some View {
        TabView {
            NavigationStack { CheckInView() }.tabItem { Label("Check-in", systemImage: "sun.max") }
            NavigationStack { TrendsView() }.tabItem { Label("Trends", systemImage: "chart.bar.xaxis") }
            NavigationStack { HistoryView() }.tabItem { Label("History", systemImage: "calendar") }
            NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(.teal)
        .environment(\.timeZone, store.timeZone)
        .alert("Please check", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .overlay {
            if !store.storageAvailable {
                ContentUnavailableView("Saved data unavailable", systemImage: "lock.shield", description: Text("Your data has not been overwritten. Reopen the app after unlocking your phone."))
                    .background(.background)
            }
        }
    }
}

struct CheckInView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var date = Date()
    var body: some View {
        VStack(spacing: 0) {
            DatePicker("Waking date", selection: $date, in: ...Date(), displayedComponents: .date)
                .padding().background(.thinMaterial)
            EntryEditor(date: date).id(DayKey.string(for: date, timeZone: store.timeZone))
        }
        .navigationTitle("Daily check-in")
    }
}

/// In-memory editing state shared by the date picker and History editor.
/// Only Save commits these strings as validated diary values to disk.
struct EntryDraft {
    var drinks = ""
    var lastDrink = ""
    var notes = ""
    var fields: [Metric: String] = [:]

    init(entry: DailyEntry? = nil) {
        guard let entry else { return }
        drinks = entry.drinks.map { String($0) } ?? ""
        lastDrink = entry.lastDrinkTime ?? ""
        notes = entry.notes
        fields = entry.values.mapValues { String($0) }
        for metric in [Metric.sleepQuality, .energy, .mood, .anxiety] {
            // Picker tags are whole numbers. Unexpected values stay unselected
            // instead of trapping on conversion or silently being rounded.
            if let value = entry.values[metric], value.isFinite,
               (1...5).contains(value), value.rounded() == value {
                fields[metric] = String(Int(value))
            }
        }
    }
}

struct EntryEditor: View {
    @EnvironmentObject private var store: TrackerStore
    let date: Date
    @State private var draft = EntryDraft()
    @State private var saved = false
    @State private var dirty = false
    private let ratings: [Metric] = [.sleepQuality, .energy, .mood, .anxiety]
    private let scores: [Metric] = [.appleSleepScore, .ouraSleepScore, .ouraReadiness, .ouraHRV, .ouraRestingHeartRate]
    private var dayKey: String { DayKey.string(for: date, timeZone: store.timeZone) }
    private func text(_ keyPath: WritableKeyPath<EntryDraft, String>) -> Binding<String> {
        Binding(get: { draft[keyPath: keyPath] }, set: {
            draft[keyPath: keyPath] = $0
            keepDraft()
        })
    }
    private func field(_ metric: Metric) -> Binding<String> {
        Binding(get: { draft.fields[metric] ?? "" }, set: {
            draft.fields[metric] = $0
            keepDraft()
        })
    }
    private func keepDraft() {
        // Capture every edit immediately; navigation never has to save on exit.
        store.drafts[dayKey] = draft
        dirty = true
        saved = false
    }
    var body: some View {
        Form {
            Section {
                Text("Connect last evening with how you feel today.")
                    .font(.headline)
                Text("Leave anything you did not measure blank. Zero drinks means an alcohol-free evening.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Previous evening") {
                TextField("Standard drinks · leave blank if unknown", text: text(\.drinks)).keyboardType(.decimalPad)
                TextField("Last drink time · HH:mm (optional)", text: text(\.lastDrink)).keyboardType(.numbersAndPunctuation)
                Text("Use the same standard-drink definition every day. A large pour may contain more than one drink.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("This morning · 1 to 5") {
                ForEach(ratings) { metric in
                    Picker(metric.title, selection: field(metric)) {
                        Text("Not recorded").tag("")
                        ForEach(1...5, id: \.self) { Text(String($0)).tag(String($0)) }
                    }
                }
                Text("1 = lowest, 5 = highest. Higher anxiety means more anxiety; higher mood means better mood.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Optional device readings · entered manually") {
                ForEach(scores) { metric in
                    HStack {
                        Text(metric.title)
                        Spacer()
                        TextField(metric.unit, text: field(metric)).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).frame(width: 85)
                            .accessibilityLabel(metric.title)
                    }
                }
                Text("Use the score shown for this waking date. Oura overnight HRV and resting heart rate stay separate from Apple's daily values.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notes") {
                TextField("Anything that could affect today?", text: text(\.notes), axis: .vertical).lineLimit(3...6)
            }
            Section {
                Button(action: save) {
                    Label(saved ? "Check-in saved" : "Save check-in", systemImage: saved ? "checkmark.circle.fill" : "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).listRowBackground(Color.clear)
                if dirty && !saved {
                    Text("Unsaved draft · kept while switching dates or tabs. Tap Save before closing the app.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Imported readings for this date") {
                if let day = store.health(on: date), !day.values.isEmpty {
                    ForEach(Metric.allCases.filter { day.values[$0] != nil }) { metric in
                        VStack(alignment: .leading, spacing: 3) {
                            LabeledContent(metric.title, value: String(format: "%.1f %@", day.values[metric]!, metric.unit))
                            Text(day.sources[metric] ?? "Health source").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                } else { Text("No imported readings for this date.").foregroundStyle(.secondary) }
                Text("Sleep is grouped by waking date. Other Apple measurements describe this calendar day, and appear after it ends.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: load)
        .onChange(of: store.archive.entries) { _, _ in
            // A clean editor follows saved edits from History. A draft survives
            // unrelated changes; clearing the draft also handles Delete All.
            if !dirty || store.drafts[dayKey] == nil { load() }
        }
    }
    private func load() {
        if let cached = store.drafts[dayKey] {
            draft = cached
            dirty = true
            saved = false
        } else {
            draft = EntryDraft(entry: store.entry(on: date))
            dirty = false
        }
    }
    private func save() {
        func number(_ text: String, range: ClosedRange<Double>, label: String) throws -> Double? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            let formatter = NumberFormatter(); formatter.numberStyle = .decimal; formatter.isLenient = false
            // Accept only numeric input, then normalize the current locale's decimal separator.
            let normalized = trimmed.replacingOccurrences(of: formatter.decimalSeparator ?? ".", with: ".")
            guard let value = Double(normalized), value.isFinite, range.contains(value) else {
                throw EntryError.message("\(label) must be between \(range.lowerBound.formatted()) and \(range.upperBound.formatted()), or left blank.")
            }
            return value
        }
        do {
            let amount = try number(draft.drinks, range: 0...100, label: "Drinks")
            let time = draft.lastDrink.trimmingCharacters(in: .whitespacesAndNewlines)
            if !time.isEmpty && time.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) == nil {
                throw EntryError.message("Use HH:mm for last drink time, such as 21:30, or leave it blank.")
            }
            if amount == 0 && !time.isEmpty { throw EntryError.message("Clear last drink time for an alcohol-free evening.") }
            var values = store.entry(on: date).values
            for metric in ratings + scores {
                let range: ClosedRange<Double> = ratings.contains(metric) ? 1...5 : metric == .ouraHRV ? 1...1000 : metric == .ouraRestingHeartRate ? 1...300 : 0...100
                values[metric] = try number(draft.fields[metric] ?? "", range: range, label: metric.title)
            }
            let entry = DailyEntry(dayKey: DayKey.string(for: date, timeZone: store.timeZone), drinks: amount,
                lastDrinkTime: time.isEmpty ? nil : time, values: values, notes: draft.notes)
            saved = store.save(entry)
            if saved {
                store.drafts.removeValue(forKey: dayKey)
                dirty = false
            }
        } catch { store.errorMessage = error.localizedDescription }
    }
}

private enum EntryError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}
