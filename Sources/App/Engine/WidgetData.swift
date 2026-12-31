import Foundation

extension DayStrip {
    /// One digit per quarter hour of the day that begins at `start`.
    static func cells(_ readings: [GlucoseReading], start: Date) -> String {
        var worst = [Int](repeating: 0, count: quarters)
        // What a person would most want to see: a deep low, a low, far above, above, then in range.
        let rank = [0: 0, 3: 1, 4: 2, 5: 3, 2: 4, 1: 5]
        for r in readings {
            let q = Int(r.date.timeIntervalSince(start) / 900)
            guard worst.indices.contains(q) else { continue }
            let level = r.mgdl < 54 ? 1 : r.mgdl < 70 ? 2 : r.mgdl <= 180 ? 3 : r.mgdl <= 250 ? 4 : 5
            if rank[level]! > rank[worst[q]]! { worst[q] = level }
        }
        return worst.map(String.init).joined()
    }

    /// Days with at least one reading, oldest first. Readings and doses must be in order.
    static func days(_ readings: [GlucoseReading], doses: [Dose], calendar: Calendar = .current) -> [DayStrip] {
        let groups = Dictionary(grouping: readings) { calendar.startOfDay(for: $0.date) }
        let taken = Dictionary(grouping: doses) { calendar.startOfDay(for: $0.date) }
        let lows = Dictionary(grouping: InsightReport.lows(readings)) { calendar.startOfDay(for: $0.start) }
        return groups.keys.sorted().map { day in
            let r = groups[day]!, s = Stats(r), d = taken[day] ?? []
            return DayStrip(start: day, cells: cells(r, start: day), inRange: Int((s.inRange * 100).rounded()), mean: Int(s.mean.rounded()),
                            lows: lows[day]?.count ?? 0, lowest: r.map(\.mgdl).min() ?? 0, doses: d.count, units: d.reduce(0) { $0 + $1.units })
        }
    }

    /// Means by the quarter hour from `start`; 0 where there is no reading. Ends with the last reading.
    static func line(_ readings: [GlucoseReading], from start: Date, quarters n: Int = quarters) -> [Int] {
        var sum = [Int](repeating: 0, count: n), count = sum
        for r in readings {
            let q = Int((r.date.timeIntervalSince(start) / 900).rounded(.down))
            guard sum.indices.contains(q) else { continue }
            sum[q] += r.mgdl
            count[q] += 1
        }
        guard let end = count.lastIndex(where: { $0 > 0 }) else { return [] }
        return (0...end).map { count[$0] == 0 ? 0 : Int((Double(sum[$0]) / Double(count[$0])).rounded()) }
    }
}

extension Almanac {
    /// `readings` should reach back four months, so that last month's estimate can be made the same way.
    static func make(readings: [GlucoseReading], doses: [Dose], labs: [Database.Lab], rules: AlertRules, now: Date, calendar: Calendar = .current) -> Almanac {
        var a = Almanac(made: now, bedtime: rules.bedtime)
        let today = calendar.startOfDay(for: now)
        func last(_ days: Double) -> [GlucoseReading] { readings.filter { $0.date > now.addingTimeInterval(-days * 86400) && $0.date <= now } }

        let recent = last(15)
        a.days = Array(DayStrip.days(recent, doses: doses, calendar: calendar).filter { $0.start < today }.suffix(13))

        let nights = NightCheck.byNight(recent, bedtime: rules.bedtime, calendar: calendar)
        let running = now < today.addingTimeInterval(NightCheck.wake * 3600) ? today : nil
        a.nights = nights.keys.sorted().compactMap { morning in
            let r = nights[morning]!
            guard morning <= today, let lowest = r.min(by: { $0.mgdl < $1.mgdl }), morning == running ? r.count >= 6 : Double(r.count) >= NightCheck.needed(rules.bedtime) else { return nil }
            return Night(morning: morning, lowest: lowest.mgdl, lowestAt: lowest.date, lows: Trainer.episodes(r.map { Double($0.mgdl) }).count, isOver: morning != running)
        }.suffix(7)
        if let latest = a.nights.last {
            let begin = NightCheck.start(rules.bedtime)
            a.nightLine = DayStrip.line(nights[latest.morning] ?? [], from: latest.morning.addingTimeInterval(Double(begin) * 60), quarters: (Int(NightCheck.wake) * 60 - begin + 14) / 15)
        }

        a.typical = DayBand.typicalDay(last(30), calendar: calendar).map {
            Band(minute: $0.minute, low: Int($0.p25.rounded()), mid: Int($0.p50.rounded()), high: Int($0.p75.rounded()))
        }
        if let e = A1cEstimate.make(readings: readings, labs: labs, now: now) {
            let before = A1cEstimate.make(readings: readings, labs: labs, now: now.addingTimeInterval(-30 * 86400))
            a.a1c = A1c(value: e.value, before: before.flatMap { $0.ready ? $0.value : nil }, days: Int(e.days.rounded()), isReady: e.ready)
        }
        a.weeks = (0..<12).reversed().map { w in
            let to = now.addingTimeInterval(-Double(w) * 7 * 86400), from = to.addingTimeInterval(-7 * 86400)
            let v = readings.filter { $0.date > from && $0.date <= to }.map { Double($0.mgdl) }
            return v.count >= 2 * 288 ? Int(mean(v).rounded()) : 0
        }
        return a
    }
}

extension Snapshot {
    /// `recent` and `doses` must reach back past midnight. `mgdl` is left out by the caller when the sensor is not being followed.
    static func make(recent: [GlucoseReading], doses: [Dose], forecast: Forecast?, threshold: Double, rate: Double?, rules: AlertRules, night: NightCheck.Record?, now: Date, calendar: Calendar = .current) -> Snapshot {
        let latest = recent.last
        var s = Snapshot(mgdl: latest?.mgdl, rate: rate, date: latest?.date)
        s.history = recent.filter { $0.date > now.addingTimeInterval(-3 * 3600) }.map { .init(t: $0.date, v: $0.mgdl) }
        if let f = forecast {
            s.ahead = f.middle.indices.map { .init(t: f.date($0), mid: Int(f.middle[$0].rounded()), low: Int(f.lower[$0].rounded()), high: Int(f.upper[$0].rounded())) }
            s.lowHour = f.lowHour
            s.lowAhead = f.lowHour >= threshold
        }
        s.doses = doses.filter { $0.date > now.addingTimeInterval(-26 * 3600) }
        s.doseMinutes = rules.doseMinutes
        let midnight = calendar.startOfDay(for: now), today = recent.filter { $0.date >= midnight }
        s.today = DayStrip.days(today, doses: doses.filter { $0.date >= midnight }, calendar: calendar).last
        s.line = DayStrip.line(today, from: midnight)
        if let night, night.nights >= 3 {
            s.nights = night.nights
            s.nightsWithLow = night.lows
            if let latest, ReadingLog.isLive(latest.date, now: now) { s.nightRisk = NightCheck.risk(readings: recent, record: night, calendar: calendar) }
        }
        return s
    }
}
