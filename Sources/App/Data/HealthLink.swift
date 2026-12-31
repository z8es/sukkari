import Foundation
import HealthKit

/// Shares with Apple Health once the person turns it on: glucose that Dexcom saved there and steps come in; doses and carbohydrate go out.
/// Dexcom's readings arrive there three hours late, so they fill gaps and never stand for the live number.
enum HealthLink {
    private static let store = HKHealthStore()
    private static let glucose = HKQuantityType(.bloodGlucose), steps = HKQuantityType(.stepCount), insulin = HKQuantityType(.insulinDelivery), carbs = HKQuantityType(.dietaryCarbohydrates)
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static func allow() async throws {
        guard isAvailable else { throw HealthHistory.Failure.unavailable }
        try await store.requestAuthorization(toShare: [insulin, carbs], read: [glucose, steps])
    }

    /// The phone and the watch are counted once, as the Health app does.
    static func activity(days: Int = 45, now: Date = Date()) async throws -> Activity {
        let calendar = Calendar.current, from = calendar.startOfDay(for: now.addingTimeInterval(-Double(days) * 86400))
        let query = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: steps, predicate: HKQuery.predicateForSamples(withStart: from, end: now)),
                                                          options: .cumulativeSum, anchorDate: from, intervalComponents: DateComponents(hour: 1))
        var out = Activity()
        try await query.result(for: store).enumerateStatistics(from: from, to: now) { s, _ in
            let n = Int(s.sumQuantity()?.doubleValue(for: .count()) ?? 0)
            if n > 0 { out.hours.append(.init(start: s.startDate, steps: n)) }
        }
        return out
    }

    private static func tag(_ id: UUID) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: id.uuidString, HKMetadataKeySyncVersion: Int(Date().timeIntervalSince1970)]
    }

    /// Saved again after a correction, the newer one takes the older one's place.
    static func save(_ d: Dose) {
        guard isAvailable, store.authorizationStatus(for: insulin) == .sharingAuthorized else { return }
        var about = tag(d.id)
        about[HKMetadataKeyInsulinDeliveryReason] = HKInsulinDeliveryReason.bolus.rawValue
        store.save(HKQuantitySample(type: insulin, quantity: HKQuantity(unit: .internationalUnit(), doubleValue: Double(d.units)), start: d.date, end: d.date, metadata: about)) { _, _ in }
    }

    static func save(_ m: Meal) {
        guard isAvailable, m.carbs > 0, store.authorizationStatus(for: carbs) == .sharingAuthorized else { return }
        var about = tag(m.id)
        about[HKMetadataKeyFoodType] = m.name
        store.save(HKQuantitySample(type: carbs, quantity: HKQuantity(unit: .gram(), doubleValue: Double(m.carbs)), start: m.date, end: m.date, metadata: about)) { _, _ in }
    }

    static func remove(_ id: UUID) {
        guard isAvailable else { return }
        let which = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, operatorType: .equalTo, value: id.uuidString)
        for type in [insulin, carbs] where store.authorizationStatus(for: type) == .sharingAuthorized { store.deleteObjects(of: type, predicate: which) { _, _, _ in } }
    }
}
