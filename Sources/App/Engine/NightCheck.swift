import Foundation

/// The bedtime check: the chance of a lasting low before 8 am.
/// Fitted on 14,869 bedtimes of 196 people with type 1 diabetes and tested on people it had not seen: of the nights
/// it called 45%, 44% went low; of those it called 75%, 80% did (lab/night.py). It does not know what was eaten.
enum NightCheck {
    /// This person's own nights.
    struct Record: Equatable {
        var nights = 0
        var lows = 0
        /// Their usual share of nights with a low, held near the group's until there are enough nights.
        var share: Double { (Double(lows) + 1.2) / (Double(nights) + 4) }
    }

    /// Worth a word at bedtime.
    static let limit = 0.45
    static let wake = 8.0

    /// Hours until 8 am, between 9 pm and 4 am only: the hours it was tested on.
    static func hoursLeft(at date: Date, calendar: Calendar = .current) -> Double? {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        if h >= 21 { return 24 + wake - h }
        return h <= 4 ? wake - h : nil
    }

    static func risk(readings: [GlucoseReading], record: Record, calendar: Calendar = .current) -> Double? {
        guard let last = readings.last, last.mgdl >= 70, let left = hoursLeft(at: last.date, calendar: calendar) else { return nil }
        // The reading closest to half an hour ago.
        func off(_ r: GlucoseReading) -> TimeInterval { abs(last.date.timeIntervalSince(r.date) - 1800) }
        guard let earlier = readings.min(by: { off($0) < off($1) }), off(earlier) <= 450 else { return nil }
        let slope = Double(last.mgdl - earlier.mgdl) / (last.date.timeIntervalSince(earlier.date) / 60)
        let g = log(min(max(Double(last.mgdl), 70), 350) / 120), r = min(max(slope, -3), 3), h = (left - 8) / 4
        let own = log(record.share / (1 - record.share))
        var z = -0.0619
        z += (-1.8238 + 1.6675 * h) * g
        z += (-0.4194 + 0.1369 * h) * r
        z += 0.3283 * h + 0.7538 * own
        return sigmoid(z)
    }

    /// Readings between `bedtime` (minutes after midnight) and 8 am, by the morning they led to.
    static func byNight(_ readings: [GlucoseReading], bedtime: Int, calendar: Calendar = .current) -> [Date: [GlucoseReading]] {
        let begin = Double(start(bedtime))
        var nights: [Date: [GlucoseReading]] = [:]
        for r in readings {
            let c = calendar.dateComponents([.hour, .minute], from: r.date)
            var m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            var day = calendar.startOfDay(for: r.date)
            if m >= 20 * 60 { m -= 24 * 60; day = calendar.date(byAdding: .day, value: 1, to: day) ?? day }
            if m >= begin, m < wake * 60 { nights[day, default: []].append(r) }
        }
        return nights
    }

    /// Bedtime in minutes from midnight, below zero in the evening.
    static func start(_ bedtime: Int) -> Int { bedtime >= 12 * 60 ? bedtime - 24 * 60 : bedtime }

    /// Three quarters of the readings a whole night would have.
    static func needed(_ bedtime: Int) -> Double { 0.75 * (wake * 60 - Double(start(bedtime))) / 5 }

    /// Past nights with enough readings, and how many held a lasting low.
    static func record(_ readings: [GlucoseReading], bedtime: Int, calendar: Calendar = .current) -> Record {
        let full = byNight(readings, bedtime: bedtime, calendar: calendar).values.filter { Double($0.count) >= needed(bedtime) }
        return Record(nights: full.count, lows: full.filter { !Trainer.episodes($0.map { Double($0.mgdl) }).isEmpty }.count)
    }
}
