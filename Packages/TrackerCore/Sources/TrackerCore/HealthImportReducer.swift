import Foundation

/// Device identity and software revision are retained rather than merging writers.
public struct HealthProvenance: Hashable, Sendable {
    public let identity: String
    public let label: String
    public let isAppleWatch: Bool
    public let isOura: Bool

    public init(identity: String, label: String, isAppleWatch: Bool, isOura: Bool) {
        self.identity = identity
        self.label = label
        self.isAppleWatch = isAppleWatch
        self.isOura = isOura
    }
}

public struct SleepRecord: Sendable {
    public enum State: Int, Hashable, Sendable {
        case inBed = 0, asleepUnspecified = 1, awake = 2, core = 3, deep = 4, rem = 5
        var isAsleep: Bool { self != .inBed && self != .awake }
    }
    public let id: String
    public let start: Date
    public let end: Date
    public let state: State
    public let source: HealthProvenance
    public init(id: String, start: Date, end: Date, state: State, source: HealthProvenance) {
        self.id = id; self.start = start; self.end = end; self.state = state; self.source = source
    }
}

public struct QuantityRecord: Sendable {
    public let id: String
    public let start: Date
    public let end: Date
    public let value: Double
    public let source: HealthProvenance
    public init(id: String, start: Date, end: Date, value: Double, source: HealthProvenance) {
        self.id = id; self.start = start; self.end = end; self.value = value; self.source = source
    }
}

public struct HealthImportResult: Sendable {
    public var days: [HealthDay]
    public var messages: [String]
    public init(days: [HealthDay] = [], messages: [String] = []) {
        self.days = days; self.messages = messages
    }
}

/// Reduces exact samples only. A missing or rejected day produces no value, never zero.
public enum HealthImportReducer {
    public static func sleep(_ input: [SleepRecord], start: Date, end: Date,
                             timeZone: TimeZone, oura: Bool = false) -> HealthImportResult {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var result = HealthImportResult()
        var seen = Set<String>()
        let rows = input.filter {
            (oura ? $0.source.isOura : $0.source.isAppleWatch) &&
                $0.state != .inBed && seen.insert($0.id).inserted
        }
        var wakeDay = calendar.startOfDay(for: start)
        while wakeDay < end {
            guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: wakeDay),
                  let previousNoon = calendar.date(byAdding: .day, value: -1, to: noon),
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: wakeDay) else { break }
            defer { wakeDay = nextDay }
            // A complete window is a calendar interval, not a fixed 24 hours (DST).
            guard noon <= end else { continue }
            let day = DayKey.string(for: wakeDay, timeZone: timeZone)
            let label = oura ? "Oura sleep" : "Apple sleep"
            let selected = rows.filter { $0.end > previousNoon && $0.start < noon }
                .sorted { $0.start < $1.start }
            guard !selected.isEmpty else { continue }
            guard selected.allSatisfy({ $0.end > $0.start && $0.start >= previousNoon && $0.end <= noon }) else {
                result.messages.append("\(day): \(label) skipped; invalid interval or a sample crosses noon.")
                continue
            }
            guard Set(selected.map { $0.source.identity }).count == 1 else {
                result.messages.append("\(day): \(label) skipped; multiple device/source revisions need review.")
                continue
            }
            guard !zip(selected, selected.dropFirst()).contains(where: { $0.end > $1.start }) else {
                result.messages.append("\(day): \(label) skipped; sleep classifications overlap.")
                continue
            }
            let asleep = selected.filter { $0.state.isAsleep }
            guard let first = asleep.first, let last = asleep.last else { continue }
            let session = selected.filter { $0.start >= first.start && $0.end <= last.end }
            func minutes(_ states: Set<SleepRecord.State>) -> Double {
                session.filter { states.contains($0.state) }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
            }
            let sleep = minutes([.asleepUnspecified, .core, .deep, .rem])
            guard sleep >= 120 else {
                result.messages.append("\(day): \(label) skipped; fewer than 120 recorded sleep minutes.")
                continue
            }
            var values: [Metric: Double] = [:]
            if oura {
                values[.ouraAwakeMinutes] = minutes([.awake])
            } else {
                values[.sleepMinutes] = sleep
                values[.awakeMinutes] = minutes([.awake])
                // Unspecified sleep cannot be assigned to a stage.
                if !session.contains(where: { $0.state == .asleepUnspecified }) {
                    values[.deepMinutes] = minutes([.deep])
                    values[.remMinutes] = minutes([.rem])
                }
            }
            let coverage = session.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            let gap = max(0, last.end.timeIntervalSince(first.start) - coverage) / 60
            if gap >= 1 {
                result.messages.append("\(day): \(label) has \(Int(gap.rounded())) unclassified minutes; gaps excluded from totals.")
            }
            result.days.append(HealthDay(dayKey: day, values: values,
                                         sources: Dictionary(uniqueKeysWithValues: values.keys.map { ($0, first.source.label) })))
        }
        return result
    }

    public static func quantity(_ input: [QuantityRecord], metric: Metric, start: Date, end: Date,
                                timeZone: TimeZone) -> HealthImportResult {
        guard [.hrvSDNN, .restingHeartRate, .exerciseMinutes, .respiratoryRate].contains(metric) else {
            return HealthImportResult(messages: ["Unsupported automatic metric; no values imported."])
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let firstDay = calendar.startOfDay(for: start)
        let exclusiveEnd = calendar.startOfDay(for: end)
        var seen = Set<String>()
        let rows = input.filter {
            $0.source.isAppleWatch && $0.start < exclusiveEnd && $0.end >= firstDay && seen.insert($0.id).inserted
        }
        // Do not silently drop the tail of a sample spanning midnight. Neither
        // adjacent day can be allocated accurately without the original finer data.
        var boundaryConflicts = Set<String>()
        for row in rows where row.end > row.start {
            let initial = calendar.startOfDay(for: row.start)
            let final = calendar.startOfDay(for: row.end.addingTimeInterval(-0.001))
            if initial != final {
                var cursor = initial
                while cursor <= final && cursor < exclusiveEnd {
                    if cursor >= firstDay { boundaryConflicts.insert(DayKey.string(for: cursor, timeZone: timeZone)) }
                    guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                    cursor = next
                }
            }
        }
        let groups = Dictionary(grouping: rows.filter { $0.start >= firstDay }) {
            DayKey.string(for: $0.start, timeZone: timeZone)
        }
        var result = HealthImportResult()
        for day in Set(groups.keys).union(boundaryConflicts).sorted() {
            guard !boundaryConflicts.contains(day) else {
                result.messages.append("\(day): \(metric.title) skipped; a sample crosses a calendar-day boundary.")
                continue
            }
            let selected = groups[day]!.sorted {
                $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start
            }
            guard let first = selected.first,
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: first.start)) else { continue }
            guard Set(selected.map { $0.source.identity }).count == 1 else {
                result.messages.append("\(day): \(metric.title) skipped; multiple Apple Watch sources or revisions.")
                continue
            }
            guard selected.allSatisfy({
                $0.value.isFinite && (metric == .exerciseMinutes ? $0.value >= 0 : $0.value > 0) &&
                $0.end >= $0.start && $0.end <= nextDay
            }) else {
                result.messages.append("\(day): \(metric.title) skipped; invalid value or interval crosses a calendar day.")
                continue
            }
            let value: Double
            if metric == .exerciseMinutes {
                guard selected.allSatisfy({ $0.end > $0.start }),
                      !zip(selected, selected.dropFirst()).contains(where: { $0.end > $1.start }) else {
                    result.messages.append("\(day): exercise skipped; repeated or overlapping intervals.")
                    continue
                }
                value = selected.reduce(0) { $0 + $1.value }
                guard value <= nextDay.timeIntervalSince(calendar.startOfDay(for: first.start)) / 60 else {
                    result.messages.append("\(day): exercise skipped; total exceeds the calendar day's duration.")
                    continue
                }
            } else if metric == .restingHeartRate {
                // Final timestamped estimate, not an average of successive estimates.
                let final = selected.max { $0.end < $1.end }!
                let finalEstimates = selected.filter { $0.end == final.end }
                guard Set(finalEstimates.map(\.value)).count == 1 else {
                    result.messages.append("\(day): resting heart rate skipped; conflicting final estimates.")
                    continue
                }
                value = final.value
            } else {
                value = selected.reduce(0) { $0 + $1.value } / Double(selected.count)
            }
            result.days.append(HealthDay(dayKey: day, values: [metric: value], sources: [metric: first.source.label]))
        }
        return result
    }
}
