import Foundation

/// Axes preserve each device's measurement definition, just like comparisons.
public enum ScatterAxis: Hashable, Identifiable, Sendable {
    case drinks
    case metric(Metric)

    public static var allCases: [ScatterAxis] {
        [.drinks] + Metric.allCases.map { .metric($0) }
    }

    public var id: String {
        switch self {
        case .drinks: return "drinks"
        case .metric(let metric): return metric.id
        }
    }

    public var title: String {
        switch self {
        case .drinks: return "Drinks (previous evening)"
        case .metric(let metric): return metric.title
        }
    }

    public var unit: String {
        switch self {
        case .drinks: return "drinks"
        case .metric(let metric): return metric.unit
        }
    }
}

public struct ScatterPoint: Identifiable, Equatable, Sendable {
    public let dayKey: String
    public let x: Double
    public let y: Double
    public var id: String { dayKey }

    public init(dayKey: String, x: Double, y: Double) {
        self.dayKey = dayKey
        self.x = x
        self.y = y
    }
}

public struct ScatterAnalysis: Sendable {
    /// One point per waking date, in chronological order, with both axes known.
    public let points: [ScatterPoint]
    /// Pearson's r describes association, not causation. At least three paired
    /// dates and variation in both axes are required.
    public let correlation: Double?

    public init(x: ScatterAxis, y: ScatterAxis, entries: [DailyEntry], health: [HealthDay]) {
        var entriesByDay: [String: DailyEntry] = [:]
        for entry in entries { entriesByDay[entry.dayKey] = entry }

        // Repeated Health snapshots update finite metrics independently, as in
        // Comparison. Missing or invalid values do not erase earlier readings.
        var healthByDay: [String: [Metric: Double]] = [:]
        for day in health {
            for (metric, value) in day.values where value.isFinite {
                healthByDay[day.dayKey, default: [:]][metric] = value
            }
        }

        let days = Set(entriesByDay.keys).union(healthByDay.keys).sorted()
        points = days.compactMap { dayKey in
            let entry = entriesByDay[dayKey]
            let values = healthByDay[dayKey] ?? [:]
            guard let xValue = Self.value(for: x, entry: entry, health: values),
                  let yValue = Self.value(for: y, entry: entry, health: values)
            else { return nil }
            return ScatterPoint(dayKey: dayKey, x: xValue, y: yValue)
        }
        correlation = Self.pearson(points)
    }

    private static func value(for axis: ScatterAxis, entry: DailyEntry?, health: [Metric: Double]) -> Double? {
        switch axis {
        case .drinks:
            guard let drinks = entry?.drinks, drinks.isFinite, drinks >= 0 else { return nil }
            return drinks
        case .metric(let metric):
            if let manual = entry?.values[metric], manual.isFinite { return manual }
            return health[metric]
        }
    }

    private static func pearson(_ points: [ScatterPoint]) -> Double? {
        guard points.count >= 3,
              let minimumX = points.map(\.x).min(), let maximumX = points.map(\.x).max(),
              let minimumY = points.map(\.y).min(), let maximumY = points.map(\.y).max()
        else { return nil }

        // Center before scaling to retain small changes on large baselines.
        // Halving first avoids overflow even at the limits of finite Double.
        let centerX = minimumX / 2 + maximumX / 2
        let centerY = minimumY / 2 + maximumY / 2
        let scaleX = max(abs(minimumX - centerX), abs(maximumX - centerX))
        let scaleY = max(abs(minimumY - centerY), abs(maximumY - centerY))
        guard scaleX > 0, scaleY > 0 else { return nil }

        // Welford's paired update avoids subtracting nearly equal sums of
        // squares. Normalization also prevents intermediate products overflowing.
        var meanX = 0.0
        var meanY = 0.0
        var sumXX = 0.0
        var sumYY = 0.0
        var sumXY = 0.0
        for (index, point) in points.enumerated() {
            let x = (point.x - centerX) / scaleX
            let y = (point.y - centerY) / scaleY
            let count = Double(index + 1)
            let deltaX = x - meanX
            let deltaY = y - meanY
            meanX += deltaX / count
            meanY += deltaY / count
            sumXX += deltaX * (x - meanX)
            sumYY += deltaY * (y - meanY)
            sumXY += deltaX * (y - meanY)
        }
        guard sumXX > 0, sumYY > 0 else { return nil }
        let result = sumXY / sqrt(sumXX) / sqrt(sumYY)
        guard result.isFinite else { return nil }
        return min(1, max(-1, result))
    }
}
