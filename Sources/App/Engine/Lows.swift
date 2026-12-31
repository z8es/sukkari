import Foundation

/// One low that lasted, for the person to say what it was.
struct LowSpell: Identifiable, Equatable {
    var start: Date
    var end: Date
    var lowest: Int
    /// A steep fall that sprang back, and no sugar taken: the shape of a sensor that was lain on.
    var looksPressed: Bool
    /// What he said: true for pressure on the sensor, false for a real one, nil until he has.
    var isPressed: Bool?
    /// The readings around it, for a small drawing.
    var around: [GlucoseReading]
    var id: Date { start }
    var minutes: Int { max(5, Int((end.timeIntervalSince(start) / 60).rounded())) }

    /// Newest first. One still going on is left out: that is a moment for sugar, not for sorting.
    static func all(_ readings: [GlucoseReading], sugar: [Date], judged: [Judgement], now: Date) -> [LowSpell] {
        InsightReport.lows(readings).compactMap { start, run, i -> LowSpell? in
            guard let up = (i..<run.count).first(where: { j in j + 2 < run.count && run.values[j...(j + 2)].allSatisfy { $0 >= 70 } }) ?? (now.timeIntervalSince(run.dates[run.count - 1]) > 3600 ? run.count - 1 : nil) else { return nil }
            let end = run.dates[up], treated = sugar.contains { (-1800...3600).contains($0.timeIntervalSince(start)) }
            return LowSpell(start: start, end: end, lowest: Int(run.values[i...up].min() ?? 0), looksPressed: !treated && LowShape.looksPressed(run, i),
                            isPressed: judged.first { abs($0.start.timeIntervalSince(start)) <= Judgement.near }?.isPressed,
                            around: readings.filter { $0.date >= start.addingTimeInterval(-2400) && $0.date <= end.addingTimeInterval(2400) })
        }
        .reversed()
    }
}

/// His word on one low. A pressed one leaves the statistics, never the chart or the alerts.
struct Judgement: Equatable {
    var start: Date
    var end: Date
    var isPressed: Bool
    /// Readings that arrive late can move the start of a low a little.
    static let near: TimeInterval = 20 * 60
    /// The slide into a pressed low and the climb out of it are as false as its floor.
    static let edge: TimeInterval = 600
}

/// What Claude expected at one moment, beside what the phone's own model did.
struct Expected: Identifiable, Equatable {
    var id: String
    var date: Date
    var start: Int
    /// Minutes ahead, and the glucose expected there.
    var path: [Int: Int]
    var phone: [Int: Int] = [:]
    var low: Int?
    var why = ""
    static let steps = [30, 60, 120]

    /// The average miss after so many minutes. Where both forecast the same moments, both are counted on those alone.
    struct Miss: Equatable, Identifiable { var minutes: Int; var count: Int; var claude: Double; var phone: Double?; var id: Int { minutes } }

    static func misses(_ all: [Expected], readings: [GlucoseReading]) -> [Miss] {
        steps.compactMap { m in
            let seen = all.compactMap { e -> (Double, Double?)? in
                guard let c = e.path[m], let v = readings.value(at: e.date.addingTimeInterval(Double(m) * 60)) else { return nil }
                return (abs(Double(c) - v), e.phone[m].map { abs(Double($0) - v) })
            }
            guard !seen.isEmpty else { return nil }
            let both = seen.filter { $0.1 != nil }
            if both.count * 2 >= seen.count, !both.isEmpty { return Miss(minutes: m, count: both.count, claude: mean(both.map(\.0)), phone: mean(both.map { $0.1! })) }
            return Miss(minutes: m, count: seen.count, claude: mean(seen.map(\.0)), phone: nil)
        }
    }
}

/// A meal he has eaten before, ready to be logged again as he last corrected it.
struct MealHabit: Identifiable, Equatable {
    var last: Meal
    var count: Int
    var result: MealResult?
    var id: String { Self.key(last.name) }

    static func key(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ar")).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The most frequent first, and of equals the latest.
    static func all(_ meals: [Meal], results: [MealResult], most: Int = 8) -> [MealHabit] {
        let after = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Dictionary(grouping: meals.filter { !$0.isFast && $0.carbs > 0 && !key($0.name).isEmpty && key($0.name) != key("وجبة") }) { key($0.name) }.values.compactMap { some in
            let some = some.sorted { $0.date < $1.date }
            return some.last.map { MealHabit(last: $0, count: some.count, result: some.reversed().lazy.compactMap { after[$0.id] }.first) }
        }
        .sorted { ($0.count, $0.last.date) > ($1.count, $1.last.date) }.prefix(most).map { $0 }
    }

    /// The same plate, with nothing left to guess.
    var guess: MealGuess { MealGuess(name: last.name, carbs: last.carbs, carbsLow: last.carbs, carbsHigh: last.carbs, fat: last.fat, protein: last.protein, sure: .high) }

    /// What it did the last time it could be followed to its end.
    var words: String? {
        result.map { r in "آخر مرة: من \(r.start) إلى قمة \(r.peak)، وبعد 4 ساعات \(r.end)" + (r.units > 0 ? "، مع \(Say.units(r.units))" : "") + (r.wentLow ? "، ونزل تحت 70." : ".") }
    }
}
