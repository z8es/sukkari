import Foundation

/// What Claude saw in the picture. Only the food: the units are worked out here on the phone.
struct MealGuess: Codable, Equatable {
    struct Item: Codable, Equatable { var name: String; var carbs: Int }
    enum Sure: String, Codable { case low, medium, high }
    var isFood = true
    var name: String
    var items: [Item] = []
    var carbs: Int
    var carbsLow: Int
    var carbsHigh: Int
    var fat: Int
    var protein: Int
    var sure = Sure.medium
    var note = ""
    /// When he says he ate it, in minutes before now.
    var minutesAgo = 0

    enum CodingKeys: String, CodingKey { case isFood = "is_food", name, items, carbs, carbsLow = "carbs_low", carbsHigh = "carbs_high", fat, protein, sure, note, minutesAgo = "minutes_ago" }

    /// Numbers a plate can have, in the right order, whatever came back.
    var tidy: MealGuess {
        var g = self
        g.carbs = min(max(carbs, 0), 300)
        g.carbsLow = min(max(carbsLow, 0), g.carbs)
        g.carbsHigh = min(max(carbsHigh, g.carbs), 400)
        g.fat = min(max(fat, 0), 200)
        g.protein = min(max(protein, 0), 200)
        g.minutesAgo = min(max(minutesAgo, 0), 1440)
        return g
    }

    /// The answer's shape, held by the server.
    static let schema: [String: Any] = {
        func object(_ p: [String: Any]) -> [String: Any] { ["type": "object", "properties": p, "required": p.keys.sorted(), "additionalProperties": false] }
        let text = ["type": "string"], number = ["type": "integer"]
        return object(["is_food": ["type": "boolean"], "name": text, "items": ["type": "array", "items": object(["name": text, "carbs": number])],
                       "carbs": number, "carbs_low": number, "carbs_high": number, "fat": number, "protein": number,
                       "sure": ["type": "string", "enum": ["low", "medium", "high"]], "note": text, "minutes_ago": number])
    }()
}

/// One meal as it was eaten: the carbs are what the person agreed to, `guessed` is what the picture said.
struct Meal: Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var name: String
    var carbs: Int
    var guessed: Int
    var fat = 0
    var protein = 0
    var dose: UUID?
    /// Units kept for later, and when.
    var later = 0
    var laterAt: Date?
    /// Sugar taken against a low, not a meal.
    var isFast = false

    static let fastGrams = 15
    static func sugar(_ grams: Int, at date: Date) -> Meal { Meal(date: date, name: "كارب سريع", carbs: grams, guessed: grams, isFast: true) }

    /// Enough fat, or fat with protein, to raise glucose again hours later.
    static func isFatty(fat: Int, protein: Int) -> Bool { fat >= 30 || (fat >= 20 && protein >= 40) }
    var isFatty: Bool { Self.isFatty(fat: fat, protein: protein) }
}

/// The person's own numbers. Zero means not set.
struct MealRules: Codable, Equatable {
    /// Grams of carbohydrate one unit covers, and where a part of the day has its own.
    var ratio = 0.0
    var byTime = [0.0, 0, 0, 0]
    /// How far one unit brings glucose down.
    var drop = 0.0
    var target = 110
    var mostUnits = 15
    /// A fatty meal: this much now, the rest after so many minutes. 100 is all at once.
    var nowShare = 60
    var laterAfter = 90

    func ratio(_ t: MealTime) -> Double { byTime.indices.contains(t.rawValue) && byTime[t.rawValue] > 0 ? byTime[t.rawValue] : ratio }
}

/// Units for a meal: plain arithmetic from the person's own numbers, shown with its parts.
struct MealPlan: Equatable {
    enum Hold: Equatable { case noRatio, low, lowAhead, late, tooMany(Int) }
    var units = 0
    var later = 0
    var laterAfter = 0
    var food = 0.0
    var correction = 0.0
    var working = 0.0
    var hold: Hold?

    static func make(carbs: Int, fatty: Bool, mgdl: Int?, lowAhead: Bool, doses: [Dose], rules: MealRules, doseMinutes: Int, now: Date, eaten: Date? = nil, calendar: Calendar = .current) -> MealPlan {
        var p = MealPlan()
        p.working = doses.reduce(0) { $0 + Double($1.units) * left(minutes: now.timeIntervalSince($1.date) / 60, lasts: doseMinutes) }
        if let mgdl, mgdl < 70 { p.hold = .low; return p }
        if lowAhead { p.hold = .lowAhead; return p }
        let eaten = eaten ?? now, ago = now.timeIntervalSince(eaten) / 60
        // By then most of it is in the blood, and a whole meal's dose would act too late.
        if ago >= 90 { p.hold = .late; return p }
        let ratio = rules.ratio(MealTime(eaten, calendar: calendar))
        guard ratio > 0 else { p.hold = .noRatio; return p }
        p.food = Double(carbs) / ratio
        if let mgdl, rules.drop > 0 {
            let raw = Double(mgdl - rules.target) / rules.drop
            // What still works is already on its way to bring a high number down.
            // Once the meal itself has begun to raise it, the rise is already paid for by the carbohydrate.
            p.correction = raw > 0 ? (ago > 15 ? 0 : max(0, raw - p.working)) : raw
        }
        // To the nearest unit, and down from the middle.
        let total = max(0, Int((p.food + p.correction - 0.5).rounded(.up)))
        guard total <= rules.mostUnits else { p.hold = .tooMany(total); return p }
        return p.split(total, fatty: fatty, rules: rules)
    }

    /// The same total, in one or two parts.
    func split(_ total: Int, fatty: Bool, rules: MealRules) -> MealPlan {
        var p = self
        p.units = total; p.later = 0; p.laterAfter = 0
        guard fatty, rules.nowShare < 100, total >= 3 else { return p }
        p.units = max(1, Int((Double(total) * Double(rules.nowShare) / 100).rounded()))
        p.later = total - p.units
        p.laterAfter = p.later > 0 ? rules.laterAfter : 0
        return p
    }

    /// Share of a rapid dose still to act: the exponential curve that open closed-loop systems use, peak at 75 minutes.
    /// Never shorter than four hours, since the tail outlasts the time a dose is felt.
    static func left(minutes t: Double, lasts: Int) -> Double {
        let td = Double(max(240, lasts)), tp = 75.0
        guard t > 0 else { return 1 }
        guard t < td else { return 0 }
        let tau = tp * (1 - tp / td) / (1 - 2 * tp / td), a = 2 * tau / td, s = 1 / (1 - a + (1 + a) * exp(-td / tau))
        return min(1, max(0, 1 - s * (1 - a) * ((t * t / (tau * td * (1 - a)) - t / tau - 1) * exp(-t / tau) + 1)))
    }
}

/// What followed one meal.
struct MealResult: Equatable, Identifiable {
    var meal: Meal
    var units: Int
    var start: Int
    var peak: Int
    var end: Int
    var wentLow: Bool
    /// It climbed again after the third hour.
    var roseLate: Bool
    /// Nothing else injected around it, so the meal and its dose can be weighed against each other.
    var isAlone: Bool
    var id: UUID { meal.id }

    static func all(meals: [Meal], doses: [Dose], readings: [GlucoseReading]) -> [MealResult] {
        let t = readings.map(\.date)
        func from(_ d: Date) -> Int { var lo = 0, hi = t.count; while lo < hi { let m = (lo + hi) / 2; if t[m] < d { lo = m + 1 } else { hi = m } }; return lo }
        func near(_ d: Date) -> Int? { let i = from(d); return [i - 1, i].filter { t.indices.contains($0) && abs(t[$0].timeIntervalSince(d)) <= 600 }.min { abs(t[$0].timeIntervalSince(d)) < abs(t[$1].timeIntervalSince(d)) }.map { readings[$0].mgdl } }
        return meals.filter { !$0.isFast }.compactMap { m in
            let end = m.date.addingTimeInterval(4 * 3600)
            guard let start = near(m.date), let last = near(end) else { return nil }
            let part = Array(readings[from(m.date)..<from(end)])
            guard part.count >= 36 else { return nil }
            func isLater(_ d: Dose) -> Bool { m.laterAt.map { abs($0.timeIntervalSince(d.date)) < 45 * 60 } ?? false }
            let own = doses.filter { $0.id == m.dose || (m.later > 0 && isLater($0)) }
            let other = doses.contains { d in !own.contains(d) && d.date > m.date.addingTimeInterval(-4 * 3600) && d.date < end }
            // Sugar in between moves the end as much as the dose does.
            let sugar = meals.contains { $0.isFast && $0.date > m.date.addingTimeInterval(-3600) && $0.date < end }
            let third = part.filter { $0.date > m.date.addingTimeInterval(3 * 3600) }.map(\.mgdl), before = near(m.date.addingTimeInterval(3 * 3600))
            return MealResult(meal: m, units: own.reduce(0) { $0 + $1.units }, start: start, peak: part.map(\.mgdl).max() ?? start, end: last,
                              wentLow: zip(part, part.dropFirst()).contains { $0.mgdl < 70 && $1.mgdl < 70 },
                              roseLate: before.map { b in (third.max() ?? b) >= b + 30 } ?? false, isAlone: !other && !sugar && !own.isEmpty)
        }
    }
}

/// A better ratio, read off meals that stood alone. A proposal with its evidence; it changes nothing until it is accepted.
struct RatioAdvice: Equatable {
    var time: MealTime?
    var old: Double
    var new: Double
    var meals: Int
    var endsHigher: Int

    static let fewest = 6

    static func make(results: [MealResult], rules: MealRules, calendar: Calendar = .current) -> RatioAdvice? {
        guard rules.drop > 0 else { return nil }
        let good = results.filter { $0.isAlone && $0.units > 0 && $0.meal.carbs >= 15 }
        // A part of the day with enough meals speaks for itself; otherwise all of them together.
        let groups = MealTime.allCases.map { t in (Optional(t), good.filter { MealTime($0.meal.date, calendar: calendar) == t }) } + [(nil, good)]
        for (time, some) in groups where some.count >= fewest {
            let old = time.map { rules.ratio($0) } ?? rules.ratio
            guard old > 0 else { continue }
            let seen = some.compactMap { r -> Double? in
                let needed = Double(r.units) + Double(r.end - r.start) / rules.drop
                return needed > 0.5 ? Double(r.meal.carbs) / needed : nil
            }
            guard seen.count >= fewest else { continue }
            let middle = quantile(seen, 0.5)
            let agree = Double(seen.filter { ($0 < old) == (middle < old) }.count) / Double(seen.count)
            // One step at a time: no more than a fifth away, on the half gram.
            let new = (min(max(middle, old * 0.8), old * 1.2) * 2).rounded() / 2
            guard agree >= 0.7, abs(new / old - 1) >= 0.05 else { continue }
            // More insulin is never proposed from meals that already ended in lows.
            if new < old, Double(some.filter(\.wentLow).count) / Double(some.count) > 0.1 { continue }
            return RatioAdvice(time: time, old: old, new: new, meals: some.count, endsHigher: some.filter { $0.end > $0.start + 20 }.count)
        }
        return nil
    }
}

/// A rise long after a fatty meal is not a forgotten dose, so the alert says what it is.
enum MealWatch {
    static func reword(_ a: Alert, meals: [Meal], now: Date) -> Alert {
        guard [.risingNoDose, .risingFast].contains(a.kind),
              let m = meals.last(where: { $0.isFatty && (2 * 3600...7 * 3600).contains(now.timeIntervalSince($0.date)) }) else { return a }
        var b = a
        b.title = "ارتفاع متأخر من وجبتك"
        b.body = "سكرك \(GlucoseReading.display(a.mgdl)) ويرتفع. \(m.name) \(Say.ago(m.date, now: now)) كانت دهنية."
        return b
    }

    /// The word that comes when the second part is due, written again after every reading.
    static func laterBody(_ m: Meal, latest: GlucoseReading?, lowAhead: Bool, at when: Date) -> String {
        let part = "\(Say.units(m.later, subject: true)) باقية من \(m.name)."
        guard let latest, abs(when.timeIntervalSince(latest.date)) < 12 * 60 else { return part + " شف رقمك قبلها." }
        if latest.mgdl < 90 || lowAhead { return "سكرك \(latest.display). لا تأخذ باقي الجرعة (\(Say.units(m.later))) الآن." }
        return part + " سكرك \(latest.display)."
    }
}

/// Lying on the sensor squeezes the reading down and lets it spring back. Fast food for a true low can look the same,
/// so this only names the shape; every alert still sounds.
enum LowShape {
    static func looksPressed(_ run: Run, _ i: Int) -> Bool {
        let v = run.values
        guard v.indices.contains(i), v[i] < 70, i + 1 < v.count, i > 0 else { return false }
        let fall = v[max(0, i - 3)...i].max()! - v[i + 1]
        guard let up = v[i...].firstIndex(where: { $0 >= 70 }), up - i <= 14 else { return false }
        let last = up - 1, rise = v[min(v.count - 1, last + 3)] - v[last]
        return fall >= 22 && rise >= 22
    }
}
