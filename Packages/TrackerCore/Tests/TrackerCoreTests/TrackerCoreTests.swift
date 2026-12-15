import Foundation
import XCTest
@testable import TrackerCore

final class TrackerCoreTests: XCTestCase {
    func testSampleStandardDeviationAndFiniteFiltering() throws {
        let stats = Stats(values: [2, 4, 4, 4, 5, 5, 7, 9, .nan, .infinity])
        XCTAssertEqual(stats.count, 8)
        XCTAssertEqual(try XCTUnwrap(stats.mean), 5, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(stats.standardDeviation), sqrt(32.0 / 7), accuracy: 0.000_001)
    }

    func testEmptyAndSingleObservationHaveNoSD() {
        let empty = Stats(values: [.nan, -.infinity])
        XCTAssertEqual(empty.count, 0)
        XCTAssertNil(empty.mean)
        XCTAssertNil(empty.standardDeviation)
        let single = Stats(values: [0])
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single.mean, 0)
        XCTAssertNil(single.standardDeviation)
        XCTAssertEqual(Stats(values: [3, 3]).standardDeviation, 0)
    }

    func testMissingAlcoholAndMissingMetricAreNotZero() {
        let entries = [
            DailyEntry(dayKey: "2026-01-01", drinks: 0, values: [.energy: 4]),
            DailyEntry(dayKey: "2026-01-02", drinks: nil, values: [.energy: 5]),
            DailyEntry(dayKey: "2026-01-03", drinks: 0),
            DailyEntry(dayKey: "2026-01-04", drinks: 2, values: [.energy: 3]),
            DailyEntry(dayKey: "2026-01-05", drinks: -1, values: [.energy: 1]),
            DailyEntry(dayKey: "2026-01-06", drinks: .nan, values: [.energy: 1]),
            DailyEntry(dayKey: "2026-01-07", drinks: .infinity, values: [.energy: 1])
        ]
        let result = Comparison.compare(metric: .energy, entries: entries, health: [])
        XCTAssertEqual(result.zero.count, 1)
        XCTAssertEqual(result.zero.mean, 4)
        XCTAssertEqual(result.drinking.count, 1)
        XCTAssertEqual(result.drinking.mean, 3)
    }

    func testAlcoholMatchesPreviousEveningOnTheSameWakeDate() {
        let entries = [
            DailyEntry(dayKey: "2026-01-02", drinks: 0),
            DailyEntry(dayKey: "2026-01-03", drinks: 1.5)
        ]
        let health = [
            HealthDay(dayKey: "2026-01-01", values: [.sleepMinutes: 100]),
            HealthDay(dayKey: "2026-01-02", values: [.sleepMinutes: 450]),
            HealthDay(dayKey: "2026-01-03", values: [.sleepMinutes: 390])
        ]
        let result = Comparison.compare(metric: .sleepMinutes, entries: entries, health: health)
        XCTAssertEqual(result.zero.mean, 450)
        XCTAssertEqual(result.drinking.mean, 390)
        XCTAssertEqual(result.zero.count + result.drinking.count, 2)
    }

    func testManualOverrideOnlyAffectsTheExactMetric() {
        let entry = DailyEntry(dayKey: "2026-01-02", drinks: 0, values: [.appleSleepScore: 90, .ouraSleepScore: 77])
        let day = HealthDay(dayKey: entry.dayKey, values: [.appleSleepScore: 80, .sleepMinutes: 420, .hrvSDNN: 35])
        XCTAssertEqual(Comparison.compare(metric: .appleSleepScore, entries: [entry], health: [day]).zero.mean, 90)
        XCTAssertEqual(Comparison.compare(metric: .ouraSleepScore, entries: [entry], health: [day]).zero.mean, 77)
        XCTAssertEqual(Comparison.compare(metric: .sleepMinutes, entries: [entry], health: [day]).zero.mean, 420)
        XCTAssertEqual(Comparison.compare(metric: .hrvSDNN, entries: [entry], health: [day]).zero.mean, 35)
        XCTAssertNil(Comparison.compare(metric: .ouraHRV, entries: [entry], health: [day]).zero.mean)
    }

    func testMissingIndependentMetricsStayMissingAndSnapshotsDoNotDoubleCount() {
        let entries = [DailyEntry(dayKey: "2026-01-02", drinks: 0)]
        let health = [
            HealthDay(dayKey: "2026-01-02", values: [.sleepMinutes: 420, .hrvSDNN: 35]),
            HealthDay(dayKey: "2026-01-02", values: [.sleepMinutes: 430]),
            HealthDay(dayKey: "2026-01-03", values: [.restingHeartRate: 55])
        ]
        let sleep = Comparison.compare(metric: .sleepMinutes, entries: entries, health: health)
        XCTAssertEqual(sleep.zero.count, 1)
        XCTAssertEqual(sleep.zero.mean, 430)
        XCTAssertEqual(Comparison.compare(metric: .hrvSDNN, entries: entries, health: health).zero.mean, 35)
        XCTAssertNil(Comparison.compare(metric: .restingHeartRate, entries: entries, health: health).zero.mean)
    }

    func testLatestDiaryRecordReplacesEarlierOneWithoutDoubleCounting() {
        let entries = [
            DailyEntry(dayKey: "2026-01-02", drinks: 1, values: [.energy: 1]),
            DailyEntry(dayKey: "2026-01-02", drinks: 0, values: [.energy: 4])
        ]
        let result = Comparison.compare(metric: .energy, entries: entries, health: [])
        XCTAssertEqual(result.zero.count, 1)
        XCTAssertEqual(result.zero.mean, 4)
        XCTAssertEqual(result.drinking.count, 0)
    }

    func testNonFiniteMetricCannotPolluteMean() {
        let entry = DailyEntry(dayKey: "2026-01-02", drinks: 0, values: [.hrvSDNN: .nan])
        let day = HealthDay(dayKey: entry.dayKey, values: [.hrvSDNN: 35, .sleepMinutes: .infinity])
        XCTAssertEqual(Comparison.compare(metric: .hrvSDNN, entries: [entry], health: [day]).zero.mean, 35)
        XCTAssertEqual(Comparison.compare(metric: .sleepMinutes, entries: [entry], health: [day]).zero.count, 0)
    }

    func testCodableRoundTripPreservesNilAndDeviceSeparation() throws {
        let entry = DailyEntry(dayKey: "2026-01-02", drinks: nil, lastDrinkTime: "21:15", values: [.appleSleepScore: 90, .ouraSleepScore: 77], notes: "Synthetic test record")
        let encoded = try JSONEncoder().encode(entry)
        XCTAssertEqual(try JSONDecoder().decode(DailyEntry.self, from: encoded), entry)
        let day = HealthDay(dayKey: entry.dayKey, values: [.sleepMinutes: 420, .ouraAwakeMinutes: 30], sources: [.sleepMinutes: "Apple Watch test fixture", .ouraAwakeMinutes: "Oura test fixture"])
        XCTAssertEqual(try JSONDecoder().decode(HealthDay.self, from: JSONEncoder().encode(day)), day)
        XCTAssertEqual(entry.id, entry.dayKey)
    }

    func testDayKeyUsesExplicitTimezoneAndNoonAcrossDST() throws {
        let timezone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let spring = try XCTUnwrap(DayKey.date(for: "2026-03-08", timeZone: timezone))
        let autumn = try XCTUnwrap(DayKey.date(for: "2026-11-01", timeZone: timezone))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone
        XCTAssertEqual(calendar.component(.hour, from: spring), 12)
        XCTAssertEqual(calendar.component(.hour, from: autumn), 12)
        XCTAssertEqual(DayKey.string(for: spring, timeZone: timezone), "2026-03-08")
        XCTAssertEqual(DayKey.string(for: autumn, timeZone: timezone), "2026-11-01")
        let utc = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-02T02:00:00Z"))
        XCTAssertEqual(DayKey.string(for: utc, timeZone: timezone), "2026-01-01")
    }

    func testDayKeyRejectsMalformedAndImpossibleDates() throws {
        let timezone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        for value in ["2026-02-30", "2026-13-01", "2026-1-01", "2026-01-1", "26-01-01", "2026-01-01junk", ""] {
            XCTAssertNil(DayKey.date(for: value, timeZone: timezone), value)
        }
        XCTAssertNotNil(DayKey.date(for: "2024-02-29", timeZone: timezone))
        XCTAssertNil(DayKey.date(for: "2026-02-29", timeZone: timezone))
    }
}
