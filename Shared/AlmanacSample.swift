import Foundation

/// Invented days and nights, for the widget gallery before there is any history.
extension Almanac {
    /// A whole day by the quarter hour: three meals, and on some days an early low.
    static func sampleLine(seed: Int) -> [Int] {
        let shift = Double((seed * 7) % 5) / 5, meals: [(Double, Double)] = [(8.5, 45), (14, 82), (20.5, 62)]
        return (0..<DayStrip.quarters).map { q in
            let hour = Double(q) / 4, turn: Double = (hour + shift * 6) / 24
            var v: Double = 108 + 9 * sin(turn * 4 * Double.pi)
            for (at, size) in meals {
                let h: Double = hour - at - shift * 0.8
                guard h > 0, h < 5 else { continue }
                let shape: Double = h * exp(1 - h * 1.35)
                v += size * (0.77 + shift) * shape
            }
            if seed % 4 == 3, hour > 2.5, hour < 4.5 { v -= 55 * sin((hour - 2.5) / 2 * Double.pi) }
            if seed % 5 == 1, hour > 17.5, hour < 19 { v -= 62 * sin((hour - 17.5) / 1.5 * Double.pi) }
            return Int(v.rounded())
        }
    }

    static func sampleDay(_ start: Date, seed: Int, quarters: Int = DayStrip.quarters, doses: Int = 4, units: Int = 22) -> DayStrip {
        let v = Array(sampleLine(seed: seed).prefix(quarters))
        let digits = v.map { $0 < 54 ? "1" : $0 < 70 ? "2" : $0 <= 180 ? "3" : $0 <= 250 ? "4" : "5" }.joined()
        let good = v.filter { (70...180).contains($0) }.count, total = v.reduce(0, +)
        return DayStrip(start: start, cells: digits + String(repeating: "0", count: DayStrip.quarters - v.count),
                        inRange: Int((100 * Double(good) / Double(v.count)).rounded()), mean: total / v.count,
                        lows: v.contains { $0 < 70 } ? 1 : 0, lowest: v.min() ?? 0, doses: doses, units: units)
    }

    static var sample: Almanac {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        func day(_ back: Int) -> Date { calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        var a = Almanac(made: Date())
        a.days = (1...13).reversed().map { sampleDay(day($0), seed: $0) }
        a.nights = zip((0...6).reversed(), [92, 84, 63, 101, 96, 78, 88]).map { back, lowest in
            Night(morning: day(back), lowest: lowest, lowestAt: day(back).addingTimeInterval(3.3 * 3600), lows: lowest < 70 ? 1 : 0)
        }
        a.nightLine = [112, 110, 107, 104, 101, 98, 96, 93, 90, 88, 89, 91, 94, 96, 97, 99, 100, 102, 103, 103, 104, 106, 107, 109, 110, 112, 113, 115]
        a.typical = (0..<48).map { i in
            let turn: Double = Double(i) / 48 - 0.35, wave: Double = 14 * sin(turn * 4 * Double.pi)
            let mid = Int(wave) + (i > 26 ? 118 : 108)
            return Band(minute: i * 30, low: mid - 19, mid: mid, high: mid + 24)
        }
        a.a1c = A1c(value: 6.0, before: 6.3, days: 84, isReady: true)
        a.weeks = [128, 126, 129, 123, 121, 124, 118, 119, 115, 116, 111, 112]
        return a
    }
}
