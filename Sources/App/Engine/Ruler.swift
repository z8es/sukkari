import Foundation

/// How far back the first chart looks, and how the ruler under it is divided.
enum ChartHours: Int, CaseIterable, Identifiable {
    case three = 3, six = 6, twelve = 12, day = 24
    var id: Int { rawValue }
    var label: String { rawValue < 11 ? "\(rawValue) ساعات" : "\(rawValue) ساعة" }
    /// The size of a reading's dot. It shrinks as more of them share the width: one every five minutes, 36 to 288 of them.
    var dot: CGFloat { self == .three ? 6 : self == .six ? 4.6 : self == .twelve ? 3.4 : 2.6 }
    /// The size of the flag on a dose.
    var flag: CGFloat { self == .three || self == .six ? 22 : 18 }
    /// Minutes between the short lines of the ruler, between the middle ones, and between the long ones that carry a number.
    var ruler: Tick.Steps {
        switch self {
        case .three: return .init(short: 5, middle: 30, long: 60)
        case .six: return .init(short: 10, middle: 30, long: 60)
        case .twelve: return .init(short: 15, middle: 60, long: 120)
        case .day: return .init(short: 30, middle: 60, long: 180)
        }
    }
}

/// One line of a ruler.
struct Tick: Equatable, Identifiable {
    enum Size { case short, middle, long }
    struct Steps { var short: Int; var middle: Int; var long: Int }

    /// Its place along the chart, from 0 at the left end to 1 at the right.
    var at: Double
    var size: Size
    /// Under the long lines only.
    var label: String?
    var id: Double { at }

    /// Every line between two moments. They follow the clock on the wall, so a long one always stands at a whole hour.
    static func clock(from: Date, to: Date, _ steps: Steps, calendar: Calendar = .current) -> [Tick] {
        var out: [Tick] = [], day = calendar.startOfDay(for: from)
        while day <= to, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            let skipped = max(0, Int((from.timeIntervalSince(day) / 60 / Double(steps.short)).rounded(.up)))
            for m in Swift.stride(from: skipped * steps.short, to: 1440, by: steps.short) {
                let d = day.addingTimeInterval(Double(m) * 60)
                if d > to { break }
                out.append(tick(m, steps, at: d.timeIntervalSince(from) / to.timeIntervalSince(from)) { Say.clock(minute: $0) })
            }
            day = next
        }
        return out
    }

    /// Every line over a stretch counted in minutes from its beginning.
    static func minutes(_ length: Int, _ steps: Steps, label: (Int) -> String) -> [Tick] {
        Swift.stride(from: 0, through: length, by: steps.short).map { tick($0, steps, at: Double($0) / Double(length), label: label) }
    }

    private static func tick(_ m: Int, _ steps: Steps, at: Double, label: (Int) -> String) -> Tick {
        if m % steps.long == 0 { return Tick(at: at, size: .long, label: label(m)) }
        return Tick(at: at, size: m % steps.middle == 0 ? .middle : .short)
    }
}

extension Array where Element == GlucoseReading {
    /// What the readings say at a moment between two of them, in order of time; nothing inside a gap, before the first or after the last.
    func value(at t: Date) -> Double? {
        guard let i = firstIndex(where: { $0.date >= t }) else { return nil }
        if self[i].date == t { return Double(self[i].mgdl) }
        guard i > 0 else { return nil }
        let a = self[i - 1], b = self[i], gap = b.date.timeIntervalSince(a.date)
        guard gap < 16 * 60 else { return nil }
        return Double(a.mgdl) + Double(b.mgdl - a.mgdl) * t.timeIntervalSince(a.date) / gap
    }
}
