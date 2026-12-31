import Foundation

/// The numbers clinics use, over any stretch of readings.
struct Stats: Equatable {
    var count = 0
    var days = 0.0
    var mean = 0.0
    var cv = 0.0
    /// Shares of time, 0 to 1.
    var veryLow = 0.0, low = 0.0, inRange = 0.0, high = 0.0, veryHigh = 0.0

    var below: Double { veryLow + low }
    var above: Double { high + veryHigh }

    init(_ readings: [GlucoseReading]) {
        guard !readings.isEmpty else { return }
        let v = readings.map { Double($0.mgdl) }, n = Double(v.count)
        count = v.count
        days = n / 288
        mean = v.reduce(0, +) / n
        let sd = (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / max(1, n - 1)).squareRoot()
        cv = sd / mean
        func share(_ test: (Double) -> Bool) -> Double { Double(v.lazy.filter(test).count) / n }
        veryLow = share { $0 < 54 }
        low = share { $0 >= 54 && $0 < 70 }
        inRange = share { $0 >= 70 && $0 <= 180 }
        high = share { $0 > 180 && $0 <= 250 }
        veryHigh = share { $0 > 250 }
    }

    /// The same numbers out of sums the database has already made.
    init(count: Int, sum: Double, squares: Double, zones: [Int]) {
        guard count > 0, zones.count == 5 else { return }
        let n = Double(count)
        self.count = count
        days = n / 288
        mean = sum / n
        cv = (max(0, squares - sum * sum / n) / max(1, n - 1)).squareRoot() / mean
        veryLow = Double(zones[0]) / n
        low = Double(zones[1]) / n
        inRange = Double(zones[2]) / n
        high = Double(zones[3]) / n
        veryHigh = Double(zones[4]) / n
    }

    /// Glucose Management Indicator, the figure Clarity prints: Bergenstal et al., Diabetes Care 2018.
    /// Not the A1c: when the lab says less than 6%, it runs about 0.4 higher (ADA Standards of Care 2027, section 6).
    static func gmi(mean: Double) -> Double { 3.31 + 0.02392 * mean }

    /// The A1c a lab would be expected to find for this average: the updated equation, Diabetologia 2026,
    /// which stayed within 0.1 of the lab on average from low to high in 18,860 people.
    static func a1c(mean: Double) -> Double { mean > 0 ? 1 / (15.36 / mean + 0.0426) : 0 }
}

/// The expected lab result, and how it was reached.
struct A1cEstimate: Equatable {
    var value: Double
    /// From the sensor alone.
    var sensorOnly: Double
    /// What this person's own lab results added or took away.
    var correction: Double
    var labs: Int
    var days: Double
    /// Plain average of the last 90 days and its GMI, as Clarity prints them.
    var average: Double
    var gmi: Double { Stats.gmi(mean: average) }
    var ready: Bool { days >= 14 }

    /// Recent weeks count more, as they do in the blood: half from the last 30 days, a quarter from each 30 before.
    static func make(readings: [GlucoseReading], labs: [Database.Lab], now: Date) -> A1cEstimate? {
        guard let base = raw(readings, now: now) else { return nil }
        var gaps: [Double] = []
        for lab in labs.prefix(4) {
            if let then = raw(readings, now: lab.date), then.days >= 14 { gaps.append(lab.a1c - then.value) }
        }
        // One lab result is trusted halfway, two for two thirds: the gap is personal but not perfectly steady.
        let correction = gaps.isEmpty ? 0 : min(max(mean(gaps) * Double(gaps.count) / Double(gaps.count + 1), -1.5), 1.5)
        let quarter = readings.filter { $0.date > now.addingTimeInterval(-90 * 86400) && $0.date <= now }.map { Double($0.mgdl) }
        return A1cEstimate(value: base.value + correction, sensorOnly: base.value, correction: correction, labs: gaps.count, days: base.days, average: mean(quarter))
    }

    private static func raw(_ readings: [GlucoseReading], now: Date) -> (value: Double, days: Double)? {
        var total = 0.0, weights = 0.0, days = 0.0
        for (i, share) in [0.5, 0.25, 0.25].enumerated() {
            let to = now.addingTimeInterval(-Double(i) * 30 * 86400), from = to.addingTimeInterval(-30 * 86400)
            let part = readings.filter { $0.date > from && $0.date <= to }
            guard part.count >= 144 else { continue }
            let covered = min(1, Double(part.count) / (30 * 288))
            total += share * covered * mean(part.map { Double($0.mgdl) })
            weights += share * covered
            days += Double(part.count) / 288
        }
        guard weights > 0 else { return nil }
        return (Stats.a1c(mean: total / weights), days)
    }
}

/// One half-hour of the typical day.
struct DayBand: Equatable, Identifiable {
    var minute: Int
    var p5 = 0.0, p25 = 0.0, p50 = 0.0, p75 = 0.0, p95 = 0.0
    var id: Int { minute }

    static func typicalDay(_ readings: [GlucoseReading], calendar: Calendar = .current) -> [DayBand] {
        var bins = [[Double]](repeating: [], count: 48)
        for r in readings {
            let c = calendar.dateComponents([.hour, .minute], from: r.date)
            bins[(c.hour ?? 0) * 2 + (c.minute ?? 0) / 30].append(Double(r.mgdl))
        }
        return bins.enumerated().compactMap { i, v in
            guard v.count >= 12 else { return nil }
            return DayBand(minute: i * 30, p5: quantile(v, 0.05), p25: quantile(v, 0.25), p50: quantile(v, 0.5), p75: quantile(v, 0.75), p95: quantile(v, 0.95))
        }
    }
}

enum MealTime: Int, CaseIterable, Codable, Identifiable {
    case morning, midday, evening, night
    var id: Int { rawValue }

    init(_ date: Date, calendar: Calendar = .current) {
        switch calendar.component(.hour, from: date) {
        case 5..<11: self = .morning
        case 11..<17: self = .midday
        case 17..<23: self = .evening
        default: self = .night
        }
    }

    var label: String {
        switch self {
        case .morning: return "الصباح"
        case .midday: return "الظهر والعصر"
        case .evening: return "المساء"
        case .night: return "آخر الليل"
        }
    }
}

/// What happened after one dose.
struct DoseOutcome: Equatable {
    var dose: Dose
    var start: Double
    var peak: Double
    var minutesToPeak: Int
    var end: Double
    var wentLow: Bool
    /// Another dose was still working when this one was taken.
    var overlapped: Bool
    /// Glucose was already climbing when the dose was taken.
    var late: Bool
    var time: MealTime
    /// Value every 15 minutes from the dose to four hours after; nil where there is no reading.
    var curve: [Double?]
    var rise: Double { peak - start }

    static let step = 15, points = 17

    static func all(doses: [Dose], readings: [GlucoseReading], doseMinutes: Int, calendar: Calendar = .current) -> [DoseOutcome] {
        guard !readings.isEmpty else { return [] }
        let t = readings.map(\.date.timeIntervalSince1970), v = readings.map { Double($0.mgdl) }
        func index(_ x: Double) -> Int { // first reading at or after x
            var lo = 0, hi = t.count
            while lo < hi { let m = (lo + hi) / 2; if t[m] < x { lo = m + 1 } else { hi = m } }
            return lo
        }
        func value(_ x: Double) -> Double? {
            let i = index(x)
            let near = [i - 1, i].filter { t.indices.contains($0) }.min { abs(t[$0] - x) < abs(t[$1] - x) }
            return near.flatMap { abs(t[$0] - x) <= 450 ? v[$0] : nil }
        }
        let doses = doses.sorted { $0.date < $1.date }
        var out: [DoseOutcome] = []
        for (n, d) in doses.enumerated() {
            let at = d.date.timeIntervalSince1970
            guard let start = value(at) else { continue }
            let from = index(at), to = index(at + 3 * 3600)
            guard to - from >= 27 else { continue } // three quarters of the three hours
            let slice = v[from..<to]
            let top = slice.indices.max { v[$0] < v[$1] }!
            let long = v[from..<index(at + 4 * 3600)]
            let before = value(at - 900)
            out.append(DoseOutcome(dose: d, start: start, peak: max(start, v[top]), minutesToPeak: max(0, Int((t[top] - at) / 60)), end: v[to - 1],
                                   wentLow: zip(long, long.dropFirst()).contains { $0 < 70 && $1 < 70 },
                                   overlapped: n > 0 && d.date.timeIntervalSince(doses[n - 1].date) < Double(doseMinutes) * 60 && d.date.timeIntervalSince(doses[n - 1].date) > 900,
                                   late: before.map { (start - $0) / 15 >= 1 } ?? false, time: MealTime(d.date, calendar: calendar),
                                   curve: (0..<points).map { value(at + Double($0 * step * 60)) }))
        }
        return out
    }
}

/// One finding, with the numbers behind it. Never says how much insulin to take.
struct Insight: Identifiable, Equatable {
    enum Tone: Int { case attention = 0, good = 1, info = 2 }
    var id: String
    var tone: Tone
    var title: String
    var detail: String
    /// Larger comes first.
    var weight: Double
}

struct InsightReport: Equatable {
    var now: Date
    var today: Stats
    var periods: [Int: Stats]
    var before14: Stats
    var a1c: A1cEstimate?
    var day: [DayBand]
    var outcomes: [DoseOutcome]
    var insights: [Insight]
    var historyDays: Double
    var night = NightCheck.Record()

    /// `everything` holds the pressed lows too: the bedtime estimate decides a warning, and no warning rests on his sorting.
    static func make(readings: [GlucoseReading], everything: [GlucoseReading]? = nil, doses: [Dose], labs: [Database.Lab], rules: AlertRules, sugar: [Date] = [], now: Date, calendar: Calendar = .current) -> InsightReport {
        func last(_ days: Double, ending: Date = now) -> [GlucoseReading] {
            readings.filter { $0.date > ending.addingTimeInterval(-days * 86400) && $0.date <= ending }
        }
        let r14 = last(14), r30 = last(30), r90 = last(90)
        let before = last(14, ending: now.addingTimeInterval(-14 * 86400))
        let outcomes = DoseOutcome.all(doses: doses.filter { $0.date > now.addingTimeInterval(-60 * 86400) }, readings: last(61), doseMinutes: rules.doseMinutes, calendar: calendar)
        let s14 = Stats(r14), sBefore = Stats(before)
        var report = InsightReport(now: now, today: Stats(readings.filter { calendar.isDate($0.date, inSameDayAs: now) }),
                                   periods: [14: s14, 30: Stats(r30), 90: Stats(r90)], before14: sBefore,
                                   a1c: A1cEstimate.make(readings: readings, labs: labs, now: now), day: DayBand.typicalDay(r30, calendar: calendar),
                                   outcomes: outcomes, insights: [], historyDays: Double(readings.count) / 288,
                                   night: NightCheck.record((everything ?? readings).filter { $0.date > now.addingTimeInterval(-60 * 86400) && $0.date <= now }, bedtime: rules.bedtime, calendar: calendar))
        report.insights = find(r30: r30, s14: s14, before: sBefore, outcomes: outcomes, tally: DoseTally.make(doses: doses, now: now, calendar: calendar), sugar: sugar, calendar: calendar).sorted { $0.weight > $1.weight }
        return report
    }

    /// Lows that last, with their start times.
    static func lows(_ readings: [GlucoseReading]) -> [(start: Date, run: Run, index: Int)] {
        Run.split(readings).flatMap { run in Trainer.episodes(run.values).map { (run.dates[$0], run, $0) } }
    }

    private static func percent(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }

    static func find(r30: [GlucoseReading], s14: Stats, before: Stats, outcomes: [DoseOutcome], tally: DoseTally, sugar: [Date] = [], calendar: Calendar) -> [Insight] {
        var out: [Insight] = []
        let days = Set(r30.map { calendar.startOfDay(for: $0.date) }).count
        let lows = Self.lows(r30)

        // Time below 70 against the international target of under 4%.
        if s14.days >= 7 {
            if s14.below >= 0.04 {
                let recent = lows.filter { $0.start > (r30.last?.date ?? .distantPast).addingTimeInterval(-14 * 86400) }
                // One that was treated with sugar was a real one.
                let pressed = recent.filter { l in LowShape.looksPressed(l.run, l.index) && !sugar.contains { (-1800...3600).contains($0.timeIntervalSince(l.start)) } }.count
                let doubt = pressed >= 2 ? " ومن \(Say.lows(recent.count)) فيها، \(pressed) شكلها ضغط على الحساس: نزول حاد ورجوع سريع. افرزها تحت." : ""
                out.append(.init(id: "below", tone: .attention, title: "الهبوط أهم ما تحسّنه الآن",
                                 detail: "\(percent(s14.below)) من آخر أسبوعين تحت 70، والهدف أقل من 4%.\(doubt)", weight: 100 + s14.below * 100))
            } else {
                out.append(.init(id: "below", tone: .good, title: "الهبوط ضمن الهدف",
                                 detail: "\(percent(s14.below)) فقط تحت 70 في آخر أسبوعين.", weight: 12))
            }
            if s14.inRange < 0.7 {
                out.append(.init(id: "range", tone: .attention, title: "الوقت ضمن النطاق أقل من الهدف",
                                 detail: "\(percent(s14.inRange)) بين 70 و180، والهدف أكثر من 70%.", weight: 80))
            }
            if s14.cv > 0.36 {
                out.append(.init(id: "cv", tone: .attention, title: "تذبذب أعلى من المستقر", detail: "معامل التذبذب \(percent(s14.cv))، والمستقر 36% أو أقل.", weight: 60))
            }
        }

        // The three hours that swing most, against the three that swing least.
        if days >= 14 {
            var byHour = [[GlucoseReading]](repeating: [], count: 24)
            for r in r30 { byHour[calendar.component(.hour, from: r.date)].append(r) }
            let swing = (0..<24).map { h in Stats(byHour[h] + byHour[(h + 1) % 24] + byHour[(h + 2) % 24]) }
            let full = swing.indices.filter { swing[$0].count >= 14 * 18 }
            if full.count == 24, let most = full.max(by: { swing[$0].cv < swing[$1].cv }), let least = full.min(by: { swing[$0].cv < swing[$1].cv }),
               swing[most].cv >= Stats.swingBest, swing[most].cv >= swing[least].cv + 0.08 {
                out.append(.init(id: "swing-hours", tone: swing[most].cv > Stats.swingGoal ? .attention : .info, title: "أكثر تذبذبك \(window(most, 3))",
                                 detail: "التذبذب فيها \(percent(swing[most].cv))، وأهدأ ساعاتك \(window(least, 3)): \(percent(swing[least].cv)).", weight: 48))
            }
        }

        // The three hours of the day with most lows.
        var lowHours: Int?
        if days >= 7, lows.count >= 4 {
            var hours = [Set<Date>](repeating: [], count: 24)
            for l in lows { hours[calendar.component(.hour, from: l.start)].insert(calendar.startOfDay(for: l.start)) }
            let best = (0..<24).map { h in (h, hours[h].union(hours[(h + 1) % 24]).union(hours[(h + 2) % 24]).count) }.max { $0.1 < $1.1 }!
            let expected = Double(lows.count) / 8
            if best.1 >= 3, Double(best.1) >= 0.15 * Double(days), Double(best.1) >= 1.6 * expected {
                lowHours = best.0
                out.append(.init(id: "low-hours", tone: .attention, title: "الهبوط يتكرر \(window(best.0, 3))",
                                 detail: "بدأ هبوط في هذه الساعات خلال \(best.1) من آخر \(Say.days(days)).", weight: 95))
            }
        }

        // Doses that overlap an earlier dose, against doses on their own.
        let meals = outcomes
        let lapped = meals.filter(\.overlapped), alone = meals.filter { !$0.overlapped }
        if meals.count >= 20 {
            let share = Double(lapped.count) / Double(meals.count)
            if lapped.count >= 8, alone.count >= 8 {
                let a = Double(lapped.filter(\.wentLow).count) / Double(lapped.count), b = Double(alone.filter(\.wentLow).count) / Double(alone.count)
                if a >= b + 0.08 {
                    out.append(.init(id: "overlap", tone: .attention, title: "الجرعات المتقاربة يتبعها هبوط أكثر",
                                     detail: "بعد جرعة أُخذت وجرعة قبلها ما زالت تعمل: هبوط في \(percent(a)) من المرات. وبعد جرعة وحدها: \(percent(b)).", weight: 98))
                } else if share >= 0.3 {
                    out.append(.init(id: "overlap", tone: .info, title: "\(percent(share)) من جرعاتك متقاربة",
                                     detail: "أُخذت وجرعة قبلها ما زالت تعمل. لم يظهر معها هبوط أكثر من غيرها حتى الآن.", weight: 30))
                }
            }
        }

        // Doses taken once glucose is already climbing.
        let real = meals.filter { $0.dose.units >= 4 }
        let late = real.filter(\.late), early = real.filter { !$0.late }
        if late.count >= 6, early.count >= 6 {
            let a = quantile(late.map(\.peak), 0.5), b = quantile(early.map(\.peak), 0.5)
            if a >= b + 20 {
                out.append(.init(id: "timing", tone: .attention, title: "توقيت الجرعة يصنع فرقاً",
                                 detail: "حين أُخذت بعد أن بدأ السكر يرتفع وصلت القمة إلى \(Int(a)). وحين أُخذت قبل ذلك: \(Int(b)).", weight: 85))
            }
        }

        // The meal time that climbs most.
        let byTime = Dictionary(grouping: real, by: \.time).filter { $0.value.count >= 5 }.mapValues { quantile($0.map(\.rise), 0.5) }
        if byTime.count >= 2, let top = byTime.max(by: { $0.value < $1.value }), let least = byTime.min(by: { $0.value < $1.value }), top.value >= least.value + 20 {
            out.append(.init(id: "meal", tone: .info, title: "أعلى ارتفاع بعد وجبات \(top.key.label)",
                             detail: "يرتفع \(Int(top.value)) في المعتاد، مقابل \(Int(least.value)) في \(least.key.label).", weight: 50))
        }

        // Highs that follow lows.
        if lows.count >= 6 {
            let rebound = lows.filter { l in l.run.values[l.index..<min(l.run.count, l.index + 30)].contains { $0 > 180 } }.count
            let share = Double(rebound) / Double(lows.count)
            if share >= 0.3 {
                out.append(.init(id: "rebound", tone: .attention, title: "ارتفاع بعد علاج الهبوط",
                                 detail: "بعد \(rebound) من \(Say.lows(lows.count)) تجاوز السكر 180 خلال ساعتين ونصف. قد تكون كمية السكر السريع أكثر من الحاجة.", weight: 70))
            }
        }

        // Nights.
        if days >= 7 {
            let nights = Set(lows.filter { calendar.component(.hour, from: $0.start) < 8 }.map { calendar.startOfDay(for: $0.start) }).count
            if nights >= 3, Double(nights) >= 0.1 * Double(days), lowHours.map({ $0 >= 6 && $0 < 22 }) ?? true { // otherwise the hours above already say it
                out.append(.init(id: "nights", tone: .attention, title: "هبوط ليلي في \(nights) من آخر \(Say.nights(days))",
                                 detail: "بين منتصف الليل و8 صباحاً. راجع القاعدي إذا تغيّر مؤخراً.", weight: 90))
            } else if nights == 0 {
                out.append(.init(id: "nights", tone: .good, title: "ليالٍ بلا هبوط", detail: "لا هبوط بين منتصف الليل و8 صباحاً في آخر \(Say.days(days)).", weight: 14))
            }
        }

        // Units a day over the last two weeks, against the two before.
        func average(_ from: Int, _ to: Int) -> Double? {
            guard let a = calendar.date(byAdding: .day, value: -from, to: tally.today.date), let b = calendar.date(byAdding: .day, value: -to, to: tally.today.date) else { return nil }
            let some = tally.days.filter { $0.date >= a && $0.date < b }
            return some.count >= 10 ? Double(some.reduce(0) { $0 + $1.units }) / Double(some.count) : nil
        }
        if let new = average(14, 0), let old = average(28, 14), abs(new / old - 1) >= 0.12 {
            out.append(.init(id: "units", tone: .info, title: "جرعاتك اليومية \(new > old ? "زادت" : "نقصت") \(percent(abs(new / old - 1)))",
                             detail: "متوسطك في آخر أسبوعين \(Say.decimal(new)) وحدة في اليوم، وكان \(Say.decimal(old)) في الأسبوعين قبلهما.", weight: 45))
        }

        // Against the two weeks before.
        if s14.days >= 9, before.days >= 9 {
            let d = s14.inRange - before.inRange
            if abs(d) >= 0.03 {
                out.append(.init(id: "change", tone: d > 0 ? .good : .attention, title: d > 0 ? "أسبوعان أفضل من اللذين قبلهما" : "أسبوعان أصعب من اللذين قبلهما",
                                 detail: "الوقت ضمن النطاق \(percent(s14.inRange))، وكان \(percent(before.inRange)).", weight: d > 0 ? 40 : 65))
            }
        }
        return out
    }

    static func window(_ hour: Int, _ length: Int) -> String {
        func name(_ h: Int) -> String {
            let h = h % 24, twelve = h % 12 == 0 ? 12 : h % 12
            return "\(twelve) \(h < 12 ? "ص" : "م")"
        }
        return "بين \(name(hour)) و\(name(hour + length))"
    }
}

/// The number the wheel starts on: what this person usually logs at this hour, this long after the last dose.
/// A shortcut for the thumb, not advice.
enum UsualDose {
    static func units(at now: Date, doses: [Dose], calendar: Calendar = .current) -> Int {
        let past = doses.filter { $0.date < now }.sorted { $0.date < $1.date }.suffix(150)
        guard past.count >= 5 else { return past.last?.units ?? 4 }
        func hour(_ d: Date) -> Double { let c = calendar.dateComponents([.hour, .minute], from: d); return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 }
        let h = hour(now), gap = min(6, now.timeIntervalSince(past.last!.date) / 3600)
        let list = Array(past)
        var scored: [(Double, Int)] = []
        for i in 1..<list.count {
            let d = abs(hour(list[i].date) - h), apart = min(d, 24 - d)
            let g = min(6, list[i].date.timeIntervalSince(list[i - 1].date) / 3600)
            scored.append((apart / 3 + abs(gap - g) / 1.5, list[i].units))
        }
        let near = scored.sorted { $0.0 < $1.0 }.prefix(15).map(\.1).sorted()
        return near[(near.count - 1) / 2]
    }
}
