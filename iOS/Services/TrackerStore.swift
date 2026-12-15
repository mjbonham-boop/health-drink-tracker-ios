import Foundation
import SwiftUI
import TrackerCore
import UserNotifications

struct TrackerArchive: Codable {
    var schemaVersion = 1
    var timeZoneID = TimeZone.current.identifier
    var entries: [DailyEntry] = []
    var health: [HealthDay] = []
    var lastHealthRead: Date?
    var reminderEnabled = false
}

@MainActor
final class TrackerStore: ObservableObject {
    @Published private(set) var archive = TrackerArchive()
    @Published var errorMessage: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var healthMessages: [String] = []
    @Published private(set) var storageAvailable = true
    var drafts: [String: EntryDraft] = [:]
    private let healthService = HealthKitService()
    private let fileURL: URL
    var timeZone: TimeZone { TimeZone(identifier: archive.timeZoneID) ?? .current }
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = timeZone; return c }

    init() {
        fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HealthDrinkTracker", isDirectory: true).appendingPathComponent("tracker.json")
        do {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let loaded = try JSONDecoder().decode(TrackerArchive.self, from: Data(contentsOf: fileURL))
                guard loaded.schemaVersion == 1, TimeZone(identifier: loaded.timeZoneID) != nil else {
                    throw StorageError.invalidArchive
                }
                archive = loaded
            }
        } catch {
            storageAvailable = false
            errorMessage = "Your saved data could not be opened. It has not been overwritten. Close and reopen the app after unlocking your phone."
        }
    }

    enum StorageError: Error { case invalidArchive, unavailable }
    private func commit(_ next: TrackerArchive) throws {
        guard storageAvailable else { throw StorageError.unavailable }
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var privateFolder = folder
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try privateFolder.setResourceValues(attributes)
        let data = try JSONEncoder().encode(next)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        archive = next
    }
    func entry(on date: Date) -> DailyEntry {
        let key = DayKey.string(for: date, timeZone: timeZone)
        return archive.entries.first { $0.dayKey == key } ?? DailyEntry(dayKey: key)
    }
    func health(on date: Date) -> HealthDay? {
        let key = DayKey.string(for: date, timeZone: timeZone)
        return archive.health.first { $0.dayKey == key }
    }
    func save(_ entry: DailyEntry) -> Bool {
        var next = archive
        next.entries.removeAll { $0.dayKey == entry.dayKey }
        next.entries.append(entry)
        next.entries.sort { $0.dayKey < $1.dayKey }
        do { try commit(next); return true }
        catch { errorMessage = "Could not save this check-in. Your previous saved records are unchanged."; return false }
    }
    func refreshHealth(days: Int = 90) async {
        guard !isRefreshing, storageAvailable else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try await healthService.requestAccess()
            let now = Date()
            let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))!
            let result = await healthService.refresh(start: start, end: now, timeZone: timeZone)
            healthMessages = result.messages
            guard !result.days.isEmpty else {
                healthMessages.insert("No usable new readings were returned. Health may have no data or access may be limited. Saved readings are retained.", at: 0)
                return
            }
            var next = archive
            var combined: [String: HealthDay] = [:]
            for old in next.health {
                var existing = combined[old.dayKey] ?? HealthDay(dayKey: old.dayKey)
                existing.values.merge(old.values) { _, new in new }
                existing.sources.merge(old.sources) { _, new in new }
                combined[old.dayKey] = existing
            }
            for day in result.days {
                var existing = combined[day.dayKey] ?? HealthDay(dayKey: day.dayKey)
                if day.values[.sleepMinutes] != nil {
                    // Stage fields are one sleep summary: do not retain old stages
                    // when refreshed sleep is unclassified.
                    for metric: Metric in [.deepMinutes, .remMinutes] {
                        existing.values.removeValue(forKey: metric)
                        existing.sources.removeValue(forKey: metric)
                    }
                }
                for (metric, value) in day.values where value.isFinite {
                    existing.values[metric] = value
                    existing.sources[metric] = day.sources[metric]
                }
                combined[day.dayKey] = existing
            }
            next.health = combined.values.sorted { $0.dayKey < $1.dayKey }
            next.lastHealthRead = now
            try commit(next)
            healthMessages.insert("Imported usable readings for \(result.days.count) dates. Open a saved date to see its available measurements.", at: 0)
        } catch {
            errorMessage = "Health refresh did not finish: \(error.localizedDescription). Existing check-ins and readings were retained."
        }
    }
    func setReminder(_ enabled: Bool) async {
        let center = UNUserNotificationCenter.current()
        do {
            if enabled {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                    errorMessage = "Notifications are off. You can allow them in iPhone Settings."; return
                }
                let content = UNMutableNotificationContent()
                content.title = "Daily check-in"
                content.body = "Take a moment to record how you feel today."
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 9, minute: 0), repeats: true)
                try await center.add(UNNotificationRequest(identifier: "daily-check-in", content: content, trigger: trigger))
            } else { center.removePendingNotificationRequests(withIdentifiers: ["daily-check-in"]) }
            var next = archive; next.reminderEnabled = enabled
            do { try commit(next) }
            catch {
                if enabled { center.removePendingNotificationRequests(withIdentifiers: ["daily-check-in"]) }
                throw error
            }
        } catch { errorMessage = "Could not save reminder settings: \(error.localizedDescription)" }
    }
    func deleteAll() {
        do {
            var empty = TrackerArchive(); empty.timeZoneID = archive.timeZoneID
            try commit(empty)
            healthMessages = []
            drafts = [:]
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["daily-check-in"])
        } catch { errorMessage = "Could not delete local data. Please try again." }
    }
    func exportData() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }
}
