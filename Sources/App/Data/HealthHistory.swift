import Foundation
import HealthKit

/// Past readings that the Dexcom app has already saved in Apple Health. Read-only, and only when asked:
/// they arrive there three hours late, so they are for learning, never for the live number.
enum HealthHistory {
    enum Failure: LocalizedError {
        case unavailable, empty
        var errorDescription: String? {
            switch self {
            case .unavailable: return "تطبيق صحة غير متاح على هذا الجهاز."
            case .empty: return "لا توجد قراءات سكر في تطبيق صحة. فعّل المشاركة من تطبيق Dexcom: ‏Connections ثم Apple Health، أو استورد ملف Clarity."
            }
        }
    }

    static func load(days: Int = 120) async throws -> [GlucoseReading] {
        guard HKHealthStore.isHealthDataAvailable() else { throw Failure.unavailable }
        let store = HKHealthStore(), type = HKQuantityType(.bloodGlucose)
        try await store.requestAuthorization(toShare: [], read: [type])
        let from = Date().addingTimeInterval(-Double(days) * 86400)
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples = try await query.result(for: store)
        let unit = HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
        let dexcom = samples.filter { $0.sourceRevision.source.bundleIdentifier.lowercased().contains("dexcom") }
        guard !dexcom.isEmpty else { throw Failure.empty }
        return dexcom.map { GlucoseReading(date: $0.startDate, mgdl: Int($0.quantity.doubleValue(for: unit).rounded()), rate: nil) }
    }
}
