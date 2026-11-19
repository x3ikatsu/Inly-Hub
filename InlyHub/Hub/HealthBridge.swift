// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation
import HealthKit

/// On-device HealthKit access for the companion and Bloodbook. Nothing is sent off the phone.

#if INLY_DEVICE_TEST
/// Device-test builds signed with a free Personal Team cannot use the HealthKit entitlement.
/// HealthBridge stays in the project; Health features report as unavailable.
@MainActor
enum HealthBridge {
    static var isAvailable: Bool { false }
    static var canWriteMindful: Bool { false }
    static var canWriteStateOfMind: Bool { false }
    static func requestAuthorization() async {}
    static func recentSummary() async -> String { "" }
    static func saveMindfulSession(start: Date, end: Date) async {}
    static func saveStateOfMind(valence: Double, labels: [String]) async -> Bool { false }
    static func weekExerciseMinutes() async -> Int? { nil }
}
#else
@MainActor
enum HealthBridge {
    static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// True when the user has allowed Inly to write mindful sessions. Read permission cannot be checked.
    static var canWriteMindful: Bool {
        guard isAvailable, let type = HKCategoryType.categoryType(forIdentifier: .mindfulSession) else { return false }
        return store.authorizationStatus(for: type) == .sharingAuthorized
    }

    /// True when the user has allowed Inly to write State of Mind. Read permission cannot be checked.
    static var canWriteStateOfMind: Bool {
        guard isAvailable else { return false }
        if #available(iOS 18.0, *) {
            return store.authorizationStatus(for: HKSampleType.stateOfMindType()) == .sharingAuthorized
        }
        return false
    }

    static var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKQuantityType(.heartRate),
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.respiratoryRate),
            HKQuantityType(.stepCount),
            HKCategoryType(.sleepAnalysis),
            HKCategoryType(.mindfulSession),
            HKObjectType.workoutType(),
        ]
        if #available(iOS 18.0, *) {
            types.insert(HKSampleType.stateOfMindType())
        }
        return types
    }

    static var writeTypes: Set<HKSampleType> {
        var types: Set<HKSampleType> = [HKCategoryType(.mindfulSession)]
        if #available(iOS 18.0, *) {
            types.insert(HKSampleType.stateOfMindType())
        }
        return types
    }

    /// Shows the system Health permission sheet. Safe to call when Health is unavailable.
    static func requestAuthorization() async {
        guard isAvailable else { return }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
        } catch {
            // Caller treats this like a declined or empty result.
        }
    }

    /// One short line for the last 24 hours. Empty if Health is off, denied, or has no samples.
    static func recentSummary() async -> String {
        guard isAvailable else { return "" }
        let start = Date().addingTimeInterval(-24 * 60 * 60)
        var parts: [String] = []

        if let sleep = await sleepHours(since: start) {
            parts.append("slept \(formatDuration(sleep))")
        }
        if let rest = await latestQuantity(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), since: start) {
            parts.append("resting HR \(Int(rest.rounded()))")
        }
        if let hrv = await latestQuantity(.heartRateVariabilitySDNN, unit: HKUnit(from: "ms"), since: start) {
            parts.append("HRV \(Int(hrv.rounded())) ms")
        }
        if let hr = await latestQuantity(.heartRate, unit: HKUnit.count().unitDivided(by: .minute()), since: start) {
            parts.append("HR \(Int(hr.rounded()))")
        }
        if let breath = await latestQuantity(.respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), since: start) {
            parts.append("breathing \(String(format: "%.1f", breath))/min")
        }
        if let steps = await stepCount(since: start), steps > 0 {
            let n = Int(steps.rounded())
            parts.append("\(n.formatted()) steps")
        }
        if let workouts = await workoutCount(since: start), workouts > 0 {
            parts.append(workouts == 1 ? "1 workout" : "\(workouts) workouts")
        }

        return parts.joined(separator: "; ")
    }

    /// Writes a State of Mind sample only after the user confirms a valence. Never inferred from chat.
    static func saveStateOfMind(valence: Double, labels: [String] = []) async -> Bool {
        guard canWriteStateOfMind else { return false }
        if #available(iOS 18.0, *) {
            let v = min(1, max(-1, valence))
            let sample = HKStateOfMind(date: Date(), kind: .momentaryEmotion, valence: v, labels: [], associations: [])
            do {
                try await store.save(sample)
                return true
            } catch {
                return false
            }
        }
        return false
    }

    /// Writes a Bloodbook visit as Mindful Minutes when permitted and the visit lasted at least 30 seconds.
    static func saveMindfulSession(start: Date, end: Date) async {
        guard isAvailable, canWriteMindful, end.timeIntervalSince(start) >= 30 else { return }
        guard let type = HKCategoryType.categoryType(forIdentifier: .mindfulSession) else { return }
        let sample = HKCategorySample(type: type, value: HKCategoryValue.notApplicable.rawValue, start: start, end: end)
        do {
            try await store.save(sample)
        } catch {
            // Leave Health unchanged if the save is refused.
        }
    }

    // MARK: Queries

    private static func latestQuantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since start: Date) async -> Double? {
        let type = HKQuantityType(id)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let samples: [HKSample] = await withCheckedContinuation { cont in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                cont.resume(returning: samples ?? [])
            }
            store.execute(query)
        }
        return (samples.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
    }

    private static func stepCount(since start: Date) async -> Double? {
        let type = HKQuantityType(.stepCount)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        return await withCheckedContinuation { cont in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let value = stats?.sumQuantity()?.doubleValue(for: .count())
                cont.resume(returning: value)
            }
            store.execute(query)
        }
    }

    private static func sleepHours(since start: Date) async -> TimeInterval? {
        guard let type = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let samples: [HKSample] = await withCheckedContinuation { cont in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                cont.resume(returning: samples ?? [])
            }
            store.execute(query)
        }
        let asleep: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
        ]
        let total = samples.compactMap { $0 as? HKCategorySample }
            .filter { asleep.contains($0.value) }
            .reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
        return total > 60 ? total : nil
    }

    private static func workoutCount(since start: Date) async -> Int? {
        let type = HKObjectType.workoutType()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let samples: [HKSample] = await withCheckedContinuation { cont in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                cont.resume(returning: samples ?? [])
            }
            store.execute(query)
        }
        return samples.isEmpty ? nil : samples.count
    }

    /// Exercise minutes over the last 7 days from Apple Health workouts. Nil if Health is off or the query fails. Never invented.
    static func weekExerciseMinutes() async -> Int? {
        guard isAvailable else { return nil }
        let start = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let type = HKObjectType.workoutType()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let samples: [HKSample]? = await withCheckedContinuation { cont in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if error != nil {
                    cont.resume(returning: nil)
                } else {
                    cont.resume(returning: samples ?? [])
                }
            }
            store.execute(query)
        }
        guard let samples else { return nil }
        let total = samples.compactMap { $0 as? HKWorkout }.reduce(0.0) { $0 + $1.duration }
        return Int((total / 60).rounded())
    }

    private static func formatDuration(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0, minutes > 0 { return "\(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(minutes)m"
    }
}
#endif
