import Foundation

/// A morning diary entry. `drinks` describes the preceding evening; all manual
/// scores describe the night ending on `dayKey`. Nil means unknown, not zero.
public struct DailyEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String { dayKey }
    public var dayKey: String
    public var drinks: Double?
    public var lastDrinkTime: String?
    public var values: [Metric: Double]
    public var notes: String

    public init(
        dayKey: String,
        drinks: Double? = nil,
        lastDrinkTime: String? = nil,
        values: [Metric: Double] = [:],
        notes: String = ""
    ) {
        self.dayKey = dayKey
        self.drinks = drinks
        self.lastDrinkTime = lastDrinkTime
        self.values = values
        self.notes = notes
    }
}

/// Source-labelled daily summaries, with no raw HealthKit samples. Sleep is
/// assigned to the wake date; daily HRV/RHR/exercise/breathing use calendar date.
public struct HealthDay: Codable, Equatable, Sendable {
    public var dayKey: String
    public var values: [Metric: Double]
    public var sources: [Metric: String]

    public init(dayKey: String, values: [Metric: Double] = [:], sources: [Metric: String] = [:]) {
        self.dayKey = dayKey
        self.values = values
        self.sources = sources
    }
}

public enum DayKey {
    /// Gregorian calendar dates remain stable regardless of device locale.
    public static func string(for date: Date, timeZone: TimeZone) -> String {
        formatter(timeZone: timeZone).string(from: date)
    }

    /// Noon avoids most civil midnight/DST ambiguities. Round-tripping rejects
    /// malformed dates (including February 30) rather than silently adjusting.
    public static func date(for string: String, timeZone: TimeZone) -> Date? {
        guard string.count == 10,
              string.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil
        else { return nil }
        let parser = formatter(timeZone: timeZone)
        parser.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = parser.date(from: string + " 12:00:00"),
              self.string(for: date, timeZone: timeZone) == string
        else { return nil }
        return date
    }

    private static func formatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }
}
