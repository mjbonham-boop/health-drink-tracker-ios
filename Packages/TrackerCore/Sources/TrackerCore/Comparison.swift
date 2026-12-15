import Foundation

public struct Stats: Equatable, Sendable {
    public let count: Int
    public let mean: Double?
    /// Sample SD (n - 1), not standard error or a confidence interval.
    public let standardDeviation: Double?

    public init(values: [Double]) {
        let valid = values.filter(\.isFinite)
        count = valid.count
        guard !valid.isEmpty else {
            mean = nil
            standardDeviation = nil
            return
        }

        // Welford's algorithm avoids subtracting nearly equal sums of squares.
        var runningMean = 0.0
        var squaredDeviations = 0.0
        for (index, value) in valid.enumerated() {
            let delta = value - runningMean
            runningMean += delta / Double(index + 1)
            squaredDeviations += delta * (value - runningMean)
        }
        mean = runningMean.isFinite ? runningMean : nil
        if valid.count > 1, squaredDeviations.isFinite {
            standardDeviation = sqrt(max(0, squaredDeviations / Double(valid.count - 1)))
        } else {
            standardDeviation = nil
        }
    }
}

public struct Comparison: Equatable, Sendable {
    public let zero: Stats
    public let drinking: Stats

    public init(zero: Stats, drinking: Stats) {
        self.zero = zero
        self.drinking = drinking
    }

    /// Each date contributes once per metric, only if both alcohol and that
    /// measurement are recorded. No missing value is replaced by zero.
    public static func compare(metric: Metric, entries: [DailyEntry], health: [HealthDay]) -> Comparison {
        var entriesByDay: [String: DailyEntry] = [:]
        for entry in entries { entriesByDay[entry.dayKey] = entry }

        // Repeated snapshots update individual metrics; absent fields do not
        // erase older independent measurements. No source values are averaged.
        var healthByDay: [String: [Metric: Double]] = [:]
        for day in health {
            for (key, value) in day.values where value.isFinite {
                healthByDay[day.dayKey, default: [:]][key] = value
            }
        }

        var zero: [Double] = []
        var drinking: [Double] = []
        for key in entriesByDay.keys.sorted() {
            guard let entry = entriesByDay[key],
                  let drinks = entry.drinks, drinks.isFinite, drinks >= 0
            else { continue }
            let manual = entry.values[metric].flatMap { $0.isFinite ? $0 : nil }
            guard let value = manual ?? healthByDay[key]?[metric], value.isFinite else { continue }
            if drinks == 0 { zero.append(value) }
            else { drinking.append(value) }
        }
        return Comparison(zero: Stats(values: zero), drinking: Stats(values: drinking))
    }
}
