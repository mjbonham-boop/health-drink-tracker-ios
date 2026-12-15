import SwiftUI
import TrackerCore

struct HistoryView: View {
    @EnvironmentObject private var store: TrackerStore
    var body: some View {
        List {
            if store.archive.entries.isEmpty {
                ContentUnavailableView("No check-ins yet", systemImage: "calendar", description: Text("Saved entries will appear here. Tap a date to edit it."))
            }
            ForEach(store.archive.entries.sorted { $0.dayKey > $1.dayKey }) { entry in
                if let date = DayKey.date(for: entry.dayKey, timeZone: store.timeZone) {
                    NavigationLink {
                        EntryEditor(date: date).navigationTitle(entry.dayKey)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.dayKey).font(.headline)
                            Text(entry.drinks.map { "Previous evening: \($0.formatted()) drinks" } ?? "Drinks not recorded")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.navigationTitle("History")
    }
}
