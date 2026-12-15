import Foundation
import XCTest
@testable import TrackerCore

final class HealthImportReducerTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/New_York")!
    private let watch = HealthProvenance(identity: "watch-one|v1", label: "Apple Watch test source", isAppleWatch: true, isOura: false)
    private let watchTwo = HealthProvenance(identity: "watch-two|v1", label: "Second Apple Watch test source", isAppleWatch: true, isOura: false)
    private let oura = HealthProvenance(identity: "com.ouraring.oura|v1", label: "Oura test source", isAppleWatch: false, isOura: true)

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private var start: Date { date("2026-12-11T00:00:00-05:00") }
    private var end: Date { date("2026-12-12T12:00:00-05:00") }
    private func sleep(_ id: String, _ start: String, _ end: String, _ state: SleepRecord.State,
                       source: HealthProvenance? = nil) -> SleepRecord {
        SleepRecord(id: id, start: date(start), end: date(end), state: state, source: source ?? watch)
    }
    private func quantity(_ id: String, _ start: String, _ end: String, _ value: Double,
                          source: HealthProvenance? = nil) -> QuantityRecord {
        QuantityRecord(id: id, start: date(start), end: date(end), value: value, source: source ?? watch)
    }

    func testSleepSumsRecordedIntervalsAndNeverInventsGap() {
        let rows = [
            sleep("bed", "2026-12-10T21:00:00-05:00", "2026-12-11T05:00:00-05:00", .inBed),
            sleep("a", "2026-12-10T22:00:00-05:00", "2026-12-11T00:00:00-05:00", .core),
            sleep("b", "2026-12-11T00:00:00-05:00", "2026-12-11T00:10:00-05:00", .awake),
            sleep("c", "2026-12-11T00:10:00-05:00", "2026-12-11T02:00:00-05:00", .deep),
            sleep("d", "2026-12-11T02:20:00-05:00", "2026-12-11T04:00:00-05:00", .rem)
        ]
        let result = HealthImportReducer.sleep(rows, start: start, end: end, timeZone: zone)
        XCTAssertEqual(result.days.first?.dayKey, "2026-12-11")
        XCTAssertEqual(result.days.first?.values[.sleepMinutes], 330)
        XCTAssertEqual(result.days.first?.values[.awakeMinutes], 10)
        XCTAssertEqual(result.days.first?.values[.deepMinutes], 110)
        XCTAssertEqual(result.days.first?.values[.remMinutes], 100)
        XCTAssertTrue(result.messages.contains { $0.contains("20 unclassified minutes") })
    }

    func testOverlappingSleepRejectedRatherThanDoubleCounted() {
        let rows = [
            sleep("a", "2026-12-10T22:00:00-05:00", "2026-12-11T02:00:00-05:00", .core),
            sleep("b", "2026-12-11T01:00:00-05:00", "2026-12-11T04:00:00-05:00", .deep)
        ]
        let result = HealthImportReducer.sleep(rows, start: start, end: end, timeZone: zone)
        XCTAssertTrue(result.days.isEmpty)
        XCTAssertTrue(result.messages.contains { $0.contains("overlap") })
    }

    func testAppleAndOuraRemainSeparateAndDuplicateUUIDDoesNotDoubleCount() {
        let apple = sleep("apple", "2026-12-10T22:00:00-05:00", "2026-12-11T04:00:00-05:00", .asleepUnspecified)
        let rows = [apple, apple,
            sleep("oa", "2026-12-10T22:00:00-05:00", "2026-12-11T00:00:00-05:00", .asleepUnspecified, source: oura),
            sleep("ob", "2026-12-11T00:00:00-05:00", "2026-12-11T00:20:00-05:00", .awake, source: oura),
            sleep("oc", "2026-12-11T00:20:00-05:00", "2026-12-11T04:00:00-05:00", .asleepUnspecified, source: oura)
        ]
        let a = HealthImportReducer.sleep(rows, start: start, end: end, timeZone: zone)
        let o = HealthImportReducer.sleep(rows, start: start, end: end, timeZone: zone, oura: true)
        XCTAssertEqual(a.days.first?.values[.sleepMinutes], 360)
        XCTAssertNil(a.days.first?.values[.deepMinutes])
        XCTAssertNil(a.days.first?.values[.ouraAwakeMinutes])
        XCTAssertEqual(o.days.first?.values[.ouraAwakeMinutes], 20)
        XCTAssertEqual(o.days.first?.values.count, 1)
    }

    func testMultipleWatchSourcesAreNotArbitrarilyCombined() {
        let rows = [
            sleep("a", "2026-12-10T22:00:00-05:00", "2026-12-11T02:00:00-05:00", .core),
            sleep("b", "2026-12-11T02:00:00-05:00", "2026-12-11T04:00:00-05:00", .deep, source: watchTwo)
        ]
        let result = HealthImportReducer.sleep(rows, start: start, end: end, timeZone: zone)
        XCTAssertTrue(result.days.isEmpty)
        XCTAssertTrue(result.messages.contains { $0.contains("multiple device/source") })
    }

    func testShortSleepAndUnfinishedNoonWindowRemainMissing() {
        let short = sleep("short", "2026-12-11T03:00:00-05:00", "2026-12-11T04:00:00-05:00", .core)
        XCTAssertTrue(HealthImportReducer.sleep([short], start: start, end: end, timeZone: zone).days.isEmpty)
        let full = sleep("full", "2026-12-10T22:00:00-05:00", "2026-12-11T06:00:00-05:00", .core)
        let morning = date("2026-12-11T09:00:00-05:00")
        XCTAssertTrue(HealthImportReducer.sleep([full], start: start, end: morning, timeZone: zone).days.isEmpty)
    }

    func testDaylightSavingFallbackUsesActualElapsedTime() {
        let row = sleep("dst", "2026-10-31T22:00:00-04:00", "2026-11-01T07:00:00-05:00", .asleepUnspecified)
        let result = HealthImportReducer.sleep([row], start: date("2026-11-01T00:00:00-04:00"),
                                               end: date("2026-11-01T12:00:00-05:00"), timeZone: zone)
        XCTAssertEqual(result.days.first?.dayKey, "2026-11-01")
        XCTAssertEqual(result.days.first?.values[.sleepMinutes], 600)
    }

    func testRestingHeartRateRetainsFinalEstimateNotMean() {
        let rows = [
            quantity("a", "2026-12-11T08:00:00-05:00", "2026-12-11T08:00:00-05:00", 70),
            quantity("b", "2026-12-11T18:00:00-05:00", "2026-12-11T18:00:00-05:00", 50)
        ]
        let result = HealthImportReducer.quantity(rows, metric: .restingHeartRate, start: start, end: end, timeZone: zone)
        XCTAssertEqual(result.days.first?.values[.restingHeartRate], 50)
    }

    func testHRVAveragesIndividualSamplesAndExcludesOura() {
        let rows = [
            quantity("a", "2026-12-11T08:00:00-05:00", "2026-12-11T08:01:00-05:00", 20),
            quantity("b", "2026-12-11T12:00:00-05:00", "2026-12-11T12:01:00-05:00", 40),
            quantity("c", "2026-12-11T18:00:00-05:00", "2026-12-11T18:01:00-05:00", 60),
            quantity("o", "2026-12-11T12:00:00-05:00", "2026-12-11T12:01:00-05:00", 100, source: oura)
        ]
        let result = HealthImportReducer.quantity(rows, metric: .hrvSDNN, start: start, end: end, timeZone: zone)
        XCTAssertEqual(result.days.first?.values[.hrvSDNN], 40)
    }

    func testMultipleQuantitySourcesRejectDay() {
        let rows = [
            quantity("a", "2026-12-11T08:00:00-05:00", "2026-12-11T08:01:00-05:00", 20),
            quantity("b", "2026-12-11T18:00:00-05:00", "2026-12-11T18:01:00-05:00", 40, source: watchTwo)
        ]
        XCTAssertTrue(HealthImportReducer.quantity(rows, metric: .hrvSDNN, start: start, end: end, timeZone: zone).days.isEmpty)
    }

    func testExerciseRejectsOverlappingIntervals() {
        let rows = [
            quantity("a", "2026-12-11T08:00:00-05:00", "2026-12-11T08:30:00-05:00", 20),
            quantity("b", "2026-12-11T08:15:00-05:00", "2026-12-11T08:45:00-05:00", 20)
        ]
        let result = HealthImportReducer.quantity(rows, metric: .exerciseMinutes, start: start, end: end, timeZone: zone)
        XCTAssertTrue(result.days.isEmpty)
        XCTAssertTrue(result.messages.contains { $0.contains("overlapping") })
    }

    func testCrossMidnightQuantityInvalidatesBothDaysIncludingInitialBoundaryTail() {
        let rows = [
            quantity("cross", "2026-12-10T23:50:00-05:00", "2026-12-11T00:10:00-05:00", 20),
            quantity("good", "2026-12-11T08:00:00-05:00", "2026-12-11T08:10:00-05:00", 10)
        ]
        let result = HealthImportReducer.quantity(rows, metric: .exerciseMinutes, start: start, end: end, timeZone: zone)
        XCTAssertTrue(result.days.isEmpty)
        XCTAssertTrue(result.messages.contains { $0.contains("crosses a calendar-day") })
    }

    func testCurrentDayAndMissingSamplesAreNotZero() {
        let rows = [quantity("today", "2026-12-12T08:00:00-05:00", "2026-12-12T08:10:00-05:00", 10)]
        XCTAssertTrue(HealthImportReducer.quantity(rows, metric: .exerciseMinutes, start: start, end: end, timeZone: zone).days.isEmpty)
        XCTAssertTrue(HealthImportReducer.quantity([], metric: .hrvSDNN, start: start, end: end, timeZone: zone).days.isEmpty)
    }
}
