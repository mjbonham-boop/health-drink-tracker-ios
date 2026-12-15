import Foundation
import HealthKit
import TrackerCore

struct HealthRefreshResult {
    var days: [HealthDay]
    var messages: [String]
}

/// This adapter reads HealthKit only. It never writes diary entries or Health samples.
@MainActor
final class HealthKitService {
    private let store = HKHealthStore()

    private var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }
    private var quantityTypes: [(Metric, HKQuantityTypeIdentifier, HKUnit)] {
        [
            (.hrvSDNN, .heartRateVariabilitySDNN, .secondUnit(with: .milli)),
            (.restingHeartRate, .restingHeartRate, HKUnit.count().unitDivided(by: .minute())),
            (.exerciseMinutes, .appleExerciseTime, .minute()),
            (.respiratoryRate, .respiratoryRate, HKUnit.count().unitDivided(by: .minute()))
        ]
    }

    func requestAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw ImportError.unavailable }
        var types: Set<HKObjectType> = [sleepType]
        for (_, identifier, _) in quantityTypes { types.insert(HKQuantityType(identifier)) }
        // A successful request means the sheet completed, not that all reads were granted.
        try await store.requestAuthorization(toShare: [], read: types)
    }

    func refresh(start: Date, end: Date, timeZone: TimeZone) async -> HealthRefreshResult {
        guard HKHealthStore.isHealthDataAvailable() else {
            return HealthRefreshResult(days: [], messages: [ImportError.unavailable.localizedDescription])
        }
        guard start < end else {
            return HealthRefreshResult(days: [], messages: ["Choose a tracking start date before now."])
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let firstDay = calendar.startOfDay(for: start)
        let completedDayEnd = calendar.startOfDay(for: end)
        var days: [String: HealthDay] = [:]
        var messages = [
            "Sleep uses completed noon-to-noon windows; this morning's window is available after local noon. Daily heart, breathing and exercise measurements exclude today.",
            "Only accessible samples can be read. Empty results may mean no data, limited history, or denied permission; they do not confirm a complete health history."
        ]

        func merge(_ result: HealthImportResult) {
            messages.append(contentsOf: result.messages)
            for imported in result.days {
                let existing = days[imported.dayKey]
                let values = (existing?.values ?? [:]).merging(imported.values) { _, new in new }
                let sources = (existing?.sources ?? [:]).merging(imported.sources) { _, new in new }
                days[imported.dayKey] = HealthDay(dayKey: imported.dayKey, values: values, sources: sources)
            }
        }

        // A calendar-day buffer captures a whole preceding sleep window across DST.
        let sleepStart = calendar.date(byAdding: .day, value: -1, to: firstDay) ?? firstDay
        do {
            let samples = try await query(type: sleepType, start: sleepStart, end: end)
            let records: [SleepRecord] = samples.compactMap { sample in
                guard let sample = sample as? HKCategorySample,
                      !isManuallyEntered(sample),
                      let state = SleepRecord.State(rawValue: sample.value) else { return nil }
                return SleepRecord(id: sample.uuid.uuidString, start: sample.startDate, end: sample.endDate,
                                   state: state, source: provenance(sample))
            }
            let apple = HealthImportReducer.sleep(records, start: firstDay, end: end, timeZone: timeZone)
            let oura = HealthImportReducer.sleep(records, start: firstDay, end: end, timeZone: timeZone, oura: true)
            merge(apple)
            merge(oura)
            if apple.days.isEmpty { messages.append("No usable completed Apple Watch sleep windows returned; saved values retained.") }
            if oura.days.isEmpty { messages.append("No usable Oura awake-time windows returned; Oura manual fields are unchanged.") }
        } catch {
            messages.append("Sleep could not refresh: \(error.localizedDescription). Saved values retained.")
        }

        // Query and reduce each metric independently. One failure does not block the rest.
        for (metric, identifier, unit) in quantityTypes {
            guard firstDay < completedDayEnd else { continue }
            do {
                let samples = try await query(type: HKQuantityType(identifier), start: firstDay, end: completedDayEnd)
                let records: [QuantityRecord] = samples.compactMap { sample in
                    guard let sample = sample as? HKQuantitySample, !isManuallyEntered(sample) else { return nil }
                    return QuantityRecord(id: sample.uuid.uuidString, start: sample.startDate, end: sample.endDate,
                                          value: sample.quantity.doubleValue(for: unit), source: provenance(sample))
                }
                let result = HealthImportReducer.quantity(records, metric: metric, start: firstDay,
                                                          end: completedDayEnd, timeZone: timeZone)
                merge(result)
                if result.days.isEmpty { messages.append("No usable \(metric.title.lowercased()) samples returned; saved values retained.") }
            } catch {
                messages.append("\(metric.title) could not refresh: \(error.localizedDescription). Saved values retained.")
            }
        }
        return HealthRefreshResult(days: days.keys.sorted().compactMap { days[$0] }, messages: messages)
    }

    private func query(type: HKSampleType, start: Date, end: Date) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HKSample], Error>) in
            // No strict-end clipping: boundary-crossing intervals must reach the reducer so
            // it can reject them rather than silently treating truncated days as complete.
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) {
                _, samples, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: samples ?? []) }
            }
            store.execute(query)
        }
    }

    private func isManuallyEntered(_ sample: HKSample) -> Bool {
        (sample.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue == true
    }

    private func provenance(_ sample: HKSample) -> HealthProvenance {
        let revision = sample.sourceRevision
        let bundle = revision.source.bundleIdentifier
        let product = revision.productType ?? "unknown-product"
        let model = sample.device?.model ?? "unknown-model"
        let device = sample.device?.localIdentifier ?? "source-only"
        let version = revision.version ?? "unknown-version"
        let os = revision.operatingSystemVersion
        let operatingSystem = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        let appleBundle = bundle == "com.apple.health" || bundle.hasPrefix("com.apple.health.")
        let watchProduct = product.lowercased().hasPrefix("watch") || model.lowercased().contains("watch")
        let apple = appleBundle && watchProduct
        let oura = bundle == "com.ouraring.oura"
        let identity = [bundle, product, model, device, version, operatingSystem].joined(separator: "|")
        let label = "\(apple ? "Apple Watch" : oura ? "Oura" : "Other") · \(product) · \(bundle) · v\(version) · OS \(operatingSystem)"
        return HealthProvenance(identity: identity, label: label, isAppleWatch: apple, isOura: oura)
    }

    private enum ImportError: LocalizedError {
        case unavailable
        var errorDescription: String? {
            "Apple Health is not available on this device. Manual check-ins remain available."
        }
    }
}
