import Foundation

/// The stretches of time the first screen sets side by side.
enum Span: Int, CaseIterable, Identifiable {
    case today = 0, week = 7, fortnight = 14, month = 30, quarter = 90
    var id: Int { rawValue }

    var label: String { self == .today ? "اليوم" : "\(rawValue) \(rawValue < 11 ? "أيام" : "يوماً")" }

    /// Today begins at midnight; the others run back from this moment, as in Clarity.
    func start(_ now: Date, calendar: Calendar = .current) -> Date {
        self == .today ? calendar.startOfDay(for: now) : now.addingTimeInterval(-Double(rawValue) * 86400)
    }
}

/// Green, yellow or red, always beside a word or a goal.
enum Mark: Equatable { case good, close, off }

/// The goals are the international ones for time in range (Battelino et al., Diabetes Care 2019). For the swing they
/// give 36% as the limit and add that under 33% protects better against lows for people who take insulin.
extension Stats {
    static let lowGoal = 0.04, rangeGoal = 0.70, highGoal = 0.25, swingGoal = 0.36, swingBest = 0.33

    var lowMark: Mark { below < Self.lowGoal ? .good : .off }
    var rangeMark: Mark { inRange >= Self.rangeGoal ? .good : inRange >= 0.5 ? .close : .off }
    var highMark: Mark { above < Self.highGoal ? .good : above < 0.5 ? .close : .off }
    var swingMark: Mark { cv < Self.swingBest ? .good : cv <= Self.swingGoal ? .close : .off }
    var swingWord: String { swingMark == .good ? "مستقر" : swingMark == .close ? "قريب من الحد" : "متذبذب" }
    /// An hour of readings says something about a day; less does not.
    var isEnough: Bool { count >= 12 }

    static func percent(_ share: Double) -> String { share > 0 && share < 0.005 ? "<1%" : "\(Int((share * 100).rounded()))%" }
}

/// Units and injections for each day. As in Clarity, a day without a logged dose does not count in an average; neither
/// does today, which is not over.
struct DoseTally: Equatable {
    struct Day: Equatable, Identifiable {
        var date: Date
        var units = 0
        var shots = 0
        var id: Date { date }
    }

    struct Average: Equatable {
        var units: Double
        var shots: Double
        var days: Int
    }

    var today: Day
    /// Whole days before today that have doses, oldest first.
    var days: [Day] = []

    func average(_ span: Span, calendar: Calendar = .current) -> Average? {
        guard span != .today, let from = calendar.date(byAdding: .day, value: -span.rawValue, to: today.date) else { return nil }
        let some = days.filter { $0.date >= from }
        guard !some.isEmpty else { return nil }
        let n = Double(some.count)
        return Average(units: Double(some.reduce(0) { $0 + $1.units }) / n, shots: Double(some.reduce(0) { $0 + $1.shots }) / n, days: some.count)
    }

    static func make(doses: [Dose], now: Date, calendar: Calendar = .current) -> DoseTally {
        let midnight = calendar.startOfDay(for: now)
        let byDay = Dictionary(grouping: doses.filter { $0.date <= now.addingTimeInterval(60) }) { calendar.startOfDay(for: $0.date) }
            .mapValues { (units: $0.reduce(0) { $0 + $1.units }, shots: $0.count) }
        func day(_ d: Date) -> Day { Day(date: d, units: byDay[d]?.units ?? 0, shots: byDay[d]?.shots ?? 0) }
        return DoseTally(today: day(midnight), days: byDay.keys.filter { $0 < midnight }.sorted().map(day))
    }
}

/// When a dose was taken: so many minutes before it is saved, or at a set time.
enum DoseWhen: Equatable {
    case ago(Int), at(Date)

    func date(now: Date) -> Date {
        switch self {
        case .ago(let m): return now.addingTimeInterval(-Double(m) * 60)
        case .at(let d): return min(d, now)
        }
    }
}
