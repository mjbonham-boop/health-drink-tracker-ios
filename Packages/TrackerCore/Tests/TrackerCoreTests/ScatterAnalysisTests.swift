import Foundation
import XCTest
@testable import TrackerCore

final class ScatterAnalysisTests: XCTestCase {
    func testAxesIncludeEverySourceSpecificMetricOnce() {
        XCTAssertEqual(ScatterAxis.allCases.count, Metric.allCases.count + 1)
        XCTAssertEqual(Set(ScatterAxis.allCases.map(\.id)).count, ScatterAxis.allCases.count)
        XCTAssertEqual(ScatterAxis.allCases.first, .drinks)
        for metric in Metric.allCases {
            XCTAssertTrue(ScatterAxis.allCases.contains(.metric(metric)))
            XCTAssertEqual(ScatterAxis.metric(metric).title, metric.title)
            XCTAssertEqual(ScatterAxis.metric(metric).unit, metric.unit)
        }
    }

    func testPairsByWakeDateWithoutShiftingPreviousEveningDrinks() {
        let analysis = ScatterAnalysis(x: .drinks, y: .metric(.sleepMinutes), entries: [
            DailyEntry(dayKey: "2026-01-03", drinks: 2),
            DailyEntry(dayKey: "2026-01-02", drinks: 0)
        ], health: [
            HealthDay(dayKey: "2026-01-01", values: [.sleepMinutes: 100]),
            HealthDay(dayKey: "2026-01-03", values: [.sleepMinutes: 390]),
            HealthDay(dayKey: "2026-01-02", values: [.sleepMinutes: 450])
        ])
        XCTAssertEqual(analysis.points, [
            ScatterPoint(dayKey: "2026-01-02", x: 0, y: 450),
            ScatterPoint(dayKey: "2026-01-03", x: 2, y: 390)
        ])
        XCTAssertEqual(analysis.points.map(\.id), ["2026-01-02", "2026-01-03"])
        XCTAssertNil(analysis.correlation)
    }

    func testMetricPairsIncludeHealthOnlyAndDiaryOnlyDates() throws {
        let analysis = ScatterAnalysis(x: .metric(.hrvSDNN), y: .metric(.restingHeartRate), entries: [
            DailyEntry(dayKey: "2026-01-01", values: [.hrvSDNN: 25, .restingHeartRate: 65]),
            DailyEntry(dayKey: "2026-01-02", drinks: -1, values: [.hrvSDNN: 30])
        ], health: [
            HealthDay(dayKey: "2026-01-02", values: [.restingHeartRate: 60]),
            HealthDay(dayKey: "2026-01-03", values: [.hrvSDNN: 35, .restingHeartRate: 55])
        ])
        XCTAssertEqual(analysis.points, [
            ScatterPoint(dayKey: "2026-01-01", x: 25, y: 65),
            ScatterPoint(dayKey: "2026-01-02", x: 30, y: 60),
            ScatterPoint(dayKey: "2026-01-03", x: 35, y: 55)
        ])
        XCTAssertEqual(try XCTUnwrap(analysis.correlation), -1, accuracy: 1e-12)
    }

    func testMissingInvalidAndNegativeDrinksAreExcludedButZeroIsKept() {
        let drinks: [Double?] = [0, 1.5, nil, -1, .nan, .infinity, -.infinity]
        let entries = drinks.enumerated().map { index, value in
            DailyEntry(dayKey: "2026-01-0\(index + 1)", drinks: value, values: [.energy: 3])
        } + [DailyEntry(dayKey: "2026-01-08", drinks: 2)]
        let analysis = ScatterAnalysis(x: .metric(.energy), y: .drinks, entries: entries, health: [])
        XCTAssertEqual(analysis.points, [
            ScatterPoint(dayKey: "2026-01-01", x: 3, y: 0),
            ScatterPoint(dayKey: "2026-01-02", x: 3, y: 1.5)
        ])
    }

    func testLastDiaryReplacesWholeRecordAndHealthSnapshotsMergePerMetric() {
        let entries = [
            DailyEntry(dayKey: "2026-01-01", drinks: 4, values: [.energy: 1, .mood: 5]),
            DailyEntry(dayKey: "2026-01-01", drinks: 0, values: [.energy: 4]),
            DailyEntry(dayKey: "2026-01-02", drinks: 2, values: [.energy: 2]),
            DailyEntry(dayKey: "2026-01-02")
        ]
        let health = [
            HealthDay(dayKey: "2026-01-01", values: [.hrvSDNN: 25, .restingHeartRate: 60, .mood: 3]),
            HealthDay(dayKey: "2026-01-01", values: [.hrvSDNN: 30]),
            HealthDay(dayKey: "2026-01-01", values: [.hrvSDNN: .nan, .restingHeartRate: .infinity])
        ]
        XCTAssertEqual(ScatterAnalysis(x: .drinks, y: .metric(.energy), entries: entries, health: health).points, [
            ScatterPoint(dayKey: "2026-01-01", x: 0, y: 4)
        ])
        XCTAssertEqual(ScatterAnalysis(x: .metric(.energy), y: .metric(.mood), entries: entries, health: health).points, [
            ScatterPoint(dayKey: "2026-01-01", x: 4, y: 3)
        ])
        XCTAssertEqual(ScatterAnalysis(x: .metric(.hrvSDNN), y: .metric(.restingHeartRate), entries: [], health: health).points, [
            ScatterPoint(dayKey: "2026-01-01", x: 30, y: 60)
        ])
    }

    func testFiniteManualValuesOverrideOnlyTheirOwnMetricAndInvalidValuesFallBack() {
        let entries = [
            DailyEntry(dayKey: "2026-01-01", values: [.hrvSDNN: 40, .ouraHRV: 70]),
            DailyEntry(dayKey: "2026-01-02", values: [.hrvSDNN: .nan, .ouraHRV: .infinity]),
            DailyEntry(dayKey: "2026-01-03", values: [.hrvSDNN: 45, .ouraHRV: .nan])
        ]
        let health = [
            HealthDay(dayKey: "2026-01-01", values: [.hrvSDNN: 30, .ouraHRV: 60]),
            HealthDay(dayKey: "2026-01-02", values: [.hrvSDNN: 35, .ouraHRV: 65]),
            HealthDay(dayKey: "2026-01-03", values: [.hrvSDNN: 45])
        ]
        let analysis = ScatterAnalysis(x: .metric(.hrvSDNN), y: .metric(.ouraHRV), entries: entries, health: health)
        XCTAssertEqual(analysis.points, [
            ScatterPoint(dayKey: "2026-01-01", x: 40, y: 70),
            ScatterPoint(dayKey: "2026-01-02", x: 35, y: 65)
        ])
    }

    func testMissingAndNonFiniteMetricsNeverBecomePoints() {
        let health = [
            HealthDay(dayKey: "2026-01-01", values: [.sleepMinutes: 400]),
            HealthDay(dayKey: "2026-01-02", values: [.hrvSDNN: 30]),
            HealthDay(dayKey: "2026-01-03", values: [.sleepMinutes: .infinity, .hrvSDNN: 35]),
            HealthDay(dayKey: "2026-01-04", values: [.sleepMinutes: 420, .hrvSDNN: .nan]),
            HealthDay(dayKey: "2026-01-05", values: [.sleepMinutes: 0, .hrvSDNN: 0])
        ]
        XCTAssertEqual(ScatterAnalysis(x: .metric(.sleepMinutes), y: .metric(.hrvSDNN), entries: [], health: health).points, [
            ScatterPoint(dayKey: "2026-01-05", x: 0, y: 0)
        ])
    }

    func testPearsonCorrelationUsesPairedValuesAndSupportsBothDirections() throws {
        let positive = analysis(x: [1, 2, 3, 4], y: [3, 5, 7, 9])
        let negative = analysis(x: [1, 2, 3, 4], y: [9, 7, 5, 3])
        let uncorrelated = analysis(x: [-1, 0, 1], y: [1, -2, 1])
        let partial = analysis(x: [1, 2, 3, 4, 5], y: [2, 1, 4, 3, 5])
        XCTAssertEqual(try XCTUnwrap(positive.correlation), 1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(negative.correlation), -1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(uncorrelated.correlation), 0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(partial.correlation), 0.8, accuracy: 1e-12)
    }

    func testCorrelationRequiresThreePairsAndVariationInBothAxes() {
        XCTAssertNil(analysis(x: [], y: []).correlation)
        XCTAssertNil(analysis(x: [1], y: [2]).correlation)
        XCTAssertNil(analysis(x: [1, 2], y: [2, 4]).correlation)
        XCTAssertNil(analysis(x: [1, 1, 1], y: [1, 2, 3]).correlation)
        XCTAssertNil(analysis(x: [1, 2, 3], y: [1, 1, 1]).correlation)
        XCTAssertNil(analysis(x: [0, 0, 0], y: [0, 0, 0]).correlation)
        let tiny = Double.leastNonzeroMagnitude
        XCTAssertNil(analysis(x: [tiny, tiny, tiny], y: [1, 2, 3]).correlation)
    }

    func testCorrelationStaysStableAtLargeBaselinesAndFiniteExtremes() throws {
        let baseline = 1e15
        let shifted = analysis(x: [baseline, baseline + 1, baseline + 2], y: [1, 2, 3])
        let limit = Double.greatestFiniteMagnitude
        let extremes = analysis(x: [-limit, 0, limit], y: [limit, 0, -limit])
        let tiny = Double.leastNonzeroMagnitude
        let subnormal = analysis(x: [0, tiny, tiny * 2], y: [0, tiny * 2, tiny * 4])
        XCTAssertEqual(try XCTUnwrap(shifted.correlation), 1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(extremes.correlation), -1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(subnormal.correlation), 1, accuracy: 1e-12)
        for result in [shifted, extremes, subnormal] {
            XCTAssertTrue((-1.0...1.0).contains(try XCTUnwrap(result.correlation)))
        }
    }

    private func analysis(x: [Double], y: [Double]) -> ScatterAnalysis {
        let health = zip(x, y).enumerated().map { index, pair in
            HealthDay(dayKey: "2026-01-\(String(format: "%02d", index + 1))", values: [.hrvSDNN: pair.0, .ouraHRV: pair.1])
        }
        return ScatterAnalysis(x: .metric(.hrvSDNN), y: .metric(.ouraHRV), entries: [], health: health)
    }
}
