import SwiftUI
import UniformTypeIdentifiers

struct ArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var exporting = false
    @State private var document = ArchiveDocument(data: Data())
    @State private var confirmingDelete = false
    var body: some View {
        Form {
            Section("Apple Health") {
                Text("Import sleep, awake time, HRV, resting heart rate, exercise, and breathing rate. Oura awake time is imported separately when available.")
                Button {
                    Task { await store.refreshHealth() }
                } label: {
                    HStack { Text(store.isRefreshing ? "Reading Health…" : "Connect / refresh last 90 days"); Spacer(); if store.isRefreshing { ProgressView() } }
                }.disabled(store.isRefreshing)
                if let date = store.archive.lastHealthRead {
                    LabeledContent("Last successful import", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                Text("Tap to refresh. Imports are not a continuous live connection. Completed sleep windows end at noon; other daily measurements appear after midnight. Health can withhold readings without revealing whether permission was denied.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("A successful read does not mean every metric is current. Previous readings are retained when a query returns nothing usable. Clear local data to remove cached readings.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Array(store.healthMessages.enumerated()), id: \.offset) { _, message in
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Daily reminder") {
                Toggle("Remind me at 9:00 AM", isOn: Binding(get: { store.archive.reminderEnabled }, set: { value in Task { await store.setReminder(value) } }))
                Text("Uses your phone's local notification time. Notification text does not mention alcohol or health measurements.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Privacy and your data") {
                LabeledContent("Tracking time zone", value: store.archive.timeZoneID)
                Text("This time zone is fixed when you first open the app, so travel does not shift past dates.").font(.caption).foregroundStyle(.secondary)
                Text("Records stay on this iPhone. No account, ads, analytics, or upload server. Local records are excluded from device backups; export a copy before changing phones or uninstalling.")
                Button("Export my records as JSON") {
                    do { document = ArchiveDocument(data: try store.exportData()); exporting = true }
                    catch { store.errorMessage = "Could not prepare your export." }
                }
                Text("An export includes sensitive health and diary data. Choose a destination you trust. Importing exports is not supported in this beta.").font(.caption).foregroundStyle(.secondary)
                Button("Delete all local records", role: .destructive) { confirmingDelete = true }
                    .disabled(store.isRefreshing)
            }
            Section("About Daily Balance") {
                Text("A private journal for exploring how drinking patterns relate to sleep, recovery, and how you feel. This beta shows associations, not diagnoses or predictions of withdrawal risk.")
                Text("Apple scores and Oura sleep/readiness scores, overnight HRV, and overnight resting heart rate are manual entries. Device sources are never substituted for each other.").font(.caption)
            }
        }
        .navigationTitle("Settings")
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "daily-balance-export") { result in
            if case .failure = result { store.errorMessage = "The export could not be saved." }
        }
        .confirmationDialog("Delete all local check-ins and imported readings?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete all local records", role: .destructive) { store.deleteAll() }
        } message: { Text("This cannot be undone. Apple Health records are not deleted. The daily reminder will be turned off.") }
    }
}
