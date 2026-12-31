import Foundation

/// Steps by the hour, from Apple Health: the phone and the watch counted once.
struct Activity: Equatable {
    struct Hour: Equatable { var start: Date; var steps: Int }
    /// Oldest first, hours without a step left out.
    var hours: [Hour] = []

    func steps(from: Date, to: Date) -> Int {
        // An hour that is only partly inside counts for its part.
        Int(hours.reduce(0.0) { sum, h in
            let a = max(from, h.start), b = min(to, h.start.addingTimeInterval(3600))
            return b > a ? sum + Double(h.steps) * b.timeIntervalSince(a) / 3600 : sum
        }.rounded())
    }

    func today(_ now: Date, calendar: Calendar = .current) -> Int { steps(from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: now).addingTimeInterval(86400)) }

    /// Whole days before today.
    func days(_ now: Date, calendar: Calendar = .current) -> [Date: Int] {
        let today = calendar.startOfDay(for: now)
        return Dictionary(grouping: hours.filter { $0.start < today }) { calendar.startOfDay(for: $0.start) }.mapValues { $0.reduce(0) { $0 + $1.steps } }
    }

    static let walked = 1500, still = 400, fewest = 6

    /// What walking goes with: the climb after a dose, and the days that held most steps.
    func findings(outcomes: [DoseOutcome], readings: [GlucoseReading], now: Date, calendar: Calendar = .current) -> [Insight] {
        guard let first = hours.first?.start else { return [] }
        func percent(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
        var out: [Insight] = []
        let meals = outcomes.filter { $0.dose.units >= 4 && $0.dose.date >= first }.map { ($0, steps(from: $0.dose.date, to: $0.dose.date.addingTimeInterval(2 * 3600))) }
        let walk = meals.filter { $0.1 >= Self.walked }.map(\.0), sit = meals.filter { $0.1 <= Self.still }.map(\.0)
        if walk.count >= Self.fewest, sit.count >= Self.fewest {
            let a = quantile(walk.map(\.rise), 0.5), b = quantile(sit.map(\.rise), 0.5)
            let lowA = Double(walk.filter(\.wentLow).count) / Double(walk.count), lowB = Double(sit.filter(\.wentLow).count) / Double(sit.count)
            if abs(a - b) >= 15 || lowA >= lowB + 0.1 {
                out.append(.init(id: "walk", tone: lowA >= lowB + 0.1 ? .attention : .info, title: a <= b - 15 ? "المشي بعد الجرعة يقلل ارتفاعك" : lowA >= lowB + 0.1 ? "المشي بعد الجرعة يتبعه هبوط أكثر" : "المشي بعد الجرعة لم يقلل ارتفاعك",
                                 detail: "ارتفاعك \(Int(a)) مع المشي، و\(Int(b)) بدونه. والهبوط بعدها \(percent(lowA)) مقابل \(percent(lowB)). من \(walk.count + sit.count) جرعة.", weight: 55))
            }
        }
        let byDay = days(now, calendar: calendar), sorted = byDay.values.sorted()
        if sorted.count >= 12 {
            let middle = sorted[sorted.count / 2], groups = Dictionary(grouping: readings.filter { byDay[calendar.startOfDay(for: $0.date)] != nil }) { byDay[calendar.startOfDay(for: $0.date)]! >= middle }
            let busy = Stats(groups[true] ?? []), calm = Stats(groups[false] ?? [])
            if busy.days >= 5, calm.days >= 5, abs(busy.mean - calm.mean) >= 6 || abs(busy.below - calm.below) >= 0.02 {
                out.append(.init(id: "active", tone: busy.below >= calm.below + 0.02 ? .attention : .info, title: "أيامك الأكثر حركة",
                                 detail: "في الأيام فوق \(middle) خطوة: متوسطك \(Int(busy.mean.rounded())) وتحت 70 \(percent(busy.below)). وفي غيرها: \(Int(calm.mean.rounded())) و\(percent(calm.below)).", weight: 42))
            }
        }
        return out
    }
}
