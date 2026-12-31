import Foundation

/// Learns one person's pattern from their own history. Pulls gently toward the general model, so a
/// few days change little and a few months change more.
enum Trainer {
    /// How many extra warnings a day are acceptable, by the person's own choice.
    enum Caution: String, Codable, CaseIterable, Identifiable {
        case calm, balanced, careful
        var id: String { rawValue }
        var extraPerDay: Double { self == .calm ? 0.5 : self == .balanced ? 1 : 2 }
        var label: String { self == .calm ? "هادئ" : self == .balanced ? "متوازن" : "حذر" }
    }

    static let thresholds: [Double] = [0.18, 0.22, 0.26, 0.30, 0.35, 0.40, 0.46, 0.52]
    static let startThreshold = 0.35
    private static let riskPull = 100.0, pathPull = 1000.0

    struct Sample {
        var run: Int
        var index: Int
        var date: Date
        var glucose: Double
        var x: [Double]
        /// The general forecast, before anything personal.
        var middle: [Double]
        var down: [Double]
        var up: [Double]
        var soonLogit: Double
        var hourLogit: Double
        /// Readings 5 to 60 minutes later; empty when the run ends first.
        var next: [Double]
        var lowSoon: Double
        var lowHour: Double
        var usable: Bool
    }

    static func train(readings: [GlucoseReading], doses: [Dose], caution: Caution, now: Date,
                      forecaster: Forecaster = .shared, calendar: Calendar = .current) -> PersonalModel? {
        let from = now.addingTimeInterval(-60 * 86400)
        let runs = Run.split(readings.filter { $0.date >= from })
        let days = Double(runs.reduce(0) { $0 + $1.count }) / 288
        guard days >= 2 else { return nil }
        let samples = self.samples(runs, doses: doses, forecaster: forecaster, calendar: calendar)
        guard samples.count > 288 else { return nil }

        // Measure honestly first: learn from the older part, test on the newest.
        let cut = samples[Int(Double(samples.count) * 0.7)].date
        let older = samples.filter { $0.date < cut.addingTimeInterval(-3600) }
        var choices: [String: PersonalModel.Report] = [:]
        if days >= 5, older.count > 288 {
            var trial = fit(older, days: days, now: now)
            let newest = samples.filter { $0.date >= cut }
            for c in Caution.allCases {
                trial.threshold = pickThreshold(older, runs: runs, model: trial, caution: c)
                choices[c.rawValue] = measure(newest, runs: runs, model: trial)
            }
        }

        var model = fit(samples, days: days, now: now)
        model.threshold = pickThreshold(samples, runs: runs, model: model, caution: caution)
        model.report = choices[caution.rawValue] ?? .init()
        model.choices = choices
        return model
    }

    static func samples(_ runs: [Run], doses: [Dose], forecaster: Forecaster, calendar: Calendar) -> [Sample] {
        let doses = doses.sorted { $0.date < $1.date }
        var result: [Sample] = []
        var first = 0
        for (r, run) in runs.enumerated() where run.count > Forecaster.lags {
            for i in (Forecaster.lags - 1)..<run.count {
                let date = run.dates[i]
                while first < doses.count, date.timeIntervalSince(doses[first].date) > DoseShape.reach { first += 1 }
                var last = first
                while last < doses.count, doses[last].date <= date { last += 1 }
                let out = forecaster.run(run.window(endingAt: i)!)
                let x = PersonalModel.features(hidden: out.hidden, date: date, doses: Array(doses[first..<last]), calendar: calendar)
                let ahead = Array(run.values[(i + 1)..<min(run.count, i + 1 + Forecaster.steps)])
                func lasting(_ n: Int) -> Double {
                    let w = ahead.prefix(n + 1)
                    return zip(w, w.dropFirst()).contains { $0 < 70 && $1 < 70 } ? 1 : 0
                }
                result.append(Sample(run: r, index: i, date: date, glucose: run.values[i], x: x, middle: out.middle,
                                     down: zip(out.middle, out.lower).map(-), up: zip(out.upper, out.middle).map(-),
                                     soonLogit: out.lowSoonLogit, hourLogit: out.lowHourLogit,
                                     next: ahead.count == Forecaster.steps ? ahead : [], lowSoon: lasting(6), lowHour: lasting(11),
                                     usable: run.values[i] >= 70 && ahead.count == Forecaster.steps))
            }
        }
        return result
    }

    private static func fit(_ s: [Sample], days: Double, now: Date) -> PersonalModel {
        let risk = s.filter(\.usable), path = s.filter { !$0.next.isEmpty }
        let soon = logistic(risk.map(\.x), offset: risk.map(\.soonLogit), y: risk.map(\.lowSoon), pull: riskPull)
        let hour = logistic(risk.map(\.x), offset: risk.map(\.hourLogit), y: risk.map(\.lowHour), pull: riskPull)
        let targets = (0..<Forecaster.steps).map { k in path.map { $0.next[k] - $0.middle[k] } }
        let w = ridge(path.map(\.x), targets, pull: pathPull)
        var down = [Double](repeating: 1, count: Forecaster.steps), up = down
        if path.count > 500 {
            for k in 0..<Forecaster.steps {
                // The band should hold 8 of 10 outcomes for this person: 1 below and 1 above.
                var below: [Double] = [], above: [Double] = []
                for p in path {
                    let e = p.next[k] - (p.middle[k] + dot(w[k], p.x))
                    below.append(-e / max(1, p.down[k]))
                    above.append(e / max(1, p.up[k]))
                }
                down[k] = min(max(quantile(below, 0.9), 0.4), 2)
                up[k] = min(max(quantile(above, 0.9), 0.4), 2)
            }
        }
        return PersonalModel(soon: soon, hour: hour, path: w, spreadDown: down, spreadUp: up, threshold: startThreshold,
                             trainedAt: now, days: days, report: .init())
    }

    // MARK: Replaying the past

    struct Replay {
        var lows = 0, warned = 0, extra = 0
        var leads: [Int] = []
        var days = 0.0
    }

    /// Runs the live decision code over history and scores it against what happened next.
    static func replay(_ samples: [Sample], runs: [Run], model: PersonalModel, threshold: Double) -> Replay {
        var out = Replay()
        for (r, group) in Dictionary(grouping: samples, by: \.run) {
            let v = runs[r].values
            var watch = LowWatch()
            var alarms: [Int] = []
            for s in group.sorted(by: { $0.index < $1.index }) {
                let hour = sigmoid(s.hourLogit + dot(model.hour, s.x)), soon = sigmoid(s.soonLogit + dot(model.soon, s.x))
                if watch.step(glucose: s.glucose, lowHour: hour, lowSoon: soon, threshold: threshold) != nil { alarms.append(s.index) }
            }
            let lowest = group.map(\.index).min()!, highest = group.map(\.index).max()!
            out.days += Double(group.count) / 288
            let look = 15 // 75 minutes
            for start in episodes(v) where start >= lowest && start <= highest {
                out.lows += 1
                if let first = alarms.first(where: { $0 <= start && start - $0 <= look }) {
                    out.warned += 1
                    out.leads.append((start - first) * 5)
                }
            }
            for a in alarms {
                let w = v[a..<min(v.count, a + look + 1)]
                if !w.contains(where: { $0 < 70 }) && w.count >= 7 { out.extra += 1 }
            }
        }
        return out
    }

    /// Starts of lows that last: three readings in a row under 70. One ends after three in a row at 70 or more.
    static func episodes(_ v: [Double]) -> [Int] {
        var starts: [Int] = [], i = 0
        while i + 2 < v.count {
            if v[i] < 70, v[i + 1] < 70, v[i + 2] < 70 {
                starts.append(i)
                i += 3
                while i < v.count, !(i + 2 < v.count && v[i] >= 70 && v[i + 1] >= 70 && v[i + 2] >= 70) { i += 1 }
            } else { i += 1 }
        }
        return starts
    }

    private static func pickThreshold(_ samples: [Sample], runs: [Run], model: PersonalModel, caution: Caution) -> Double {
        let recent = samples.filter { $0.date >= (samples.last?.date ?? .distantPast).addingTimeInterval(-30 * 86400) }
        for t in thresholds {
            let r = replay(recent, runs: runs, model: model, threshold: t)
            if r.days >= 1, Double(r.extra) / r.days <= caution.extraPerDay { return t }
        }
        return thresholds.last!
    }

    private static func measure(_ samples: [Sample], runs: [Run], model: PersonalModel) -> PersonalModel.Report {
        let r = replay(samples, runs: runs, model: model, threshold: model.threshold)
        let scored = samples.filter { !$0.next.isEmpty }
        let k = 5
        let before = scored.map { abs($0.next[k] - $0.middle[k]) }, after = scored.map { abs($0.next[k] - $0.middle[k] - dot(model.path[k], $0.x)) }
        return .init(lows: r.lows, warned: r.warned, medianLead: r.leads.isEmpty ? 0 : r.leads.sorted()[r.leads.count / 2],
                     extraPerDay: r.days > 0 ? Double(r.extra) / r.days : 0, testDays: r.days, missBefore: mean(before), missAfter: mean(after))
    }

    // MARK: Small linear algebra

    static func logistic(_ x: [[Double]], offset: [Double], y: [Double], pull: Double, rounds: Int = 6) -> [Double] {
        let n = PersonalModel.featureCount
        var w = [Double](repeating: 0, count: n)
        guard !x.isEmpty else { return w }
        for _ in 0..<rounds {
            var h = [Double](repeating: 0, count: n * n), g = w.map { $0 * pull }
            for i in x.indices {
                let p = sigmoid(offset[i] + dot(w, x[i])), e = p - y[i], c = p * (1 - p) + 1e-6
                accumulate(&h, x[i], c)
                x[i].withUnsafeBufferPointer { r in for a in 0..<n { g[a] += e * r[a] } }
            }
            for a in 0..<n { h[a * n + a] += pull }
            guard let step = solve(h, [g], n)?.first else { return w }
            for a in 0..<n { w[a] -= step[a] }
        }
        return w.allSatisfy(\.isFinite) ? w : [Double](repeating: 0, count: n)
    }

    static func ridge(_ x: [[Double]], _ targets: [[Double]], pull: Double) -> [[Double]] {
        let n = PersonalModel.featureCount
        let zero = [[Double]](repeating: [Double](repeating: 0, count: n), count: targets.count)
        guard !x.isEmpty else { return zero }
        var h = [Double](repeating: 0, count: n * n), b = zero
        for i in x.indices {
            accumulate(&h, x[i], 1)
            for t in targets.indices {
                let y = targets[t][i]
                x[i].withUnsafeBufferPointer { r in for a in 0..<n { b[t][a] += r[a] * y } }
            }
        }
        for a in 0..<n { h[a * n + a] += pull }
        guard let w = solve(h, b, n), w.allSatisfy({ $0.allSatisfy(\.isFinite) }) else { return zero }
        return w
    }

    /// Adds c * x xᵀ to the lower triangle.
    private static func accumulate(_ h: inout [Double], _ x: [Double], _ c: Double) {
        let n = x.count
        h.withUnsafeMutableBufferPointer { h in
            x.withUnsafeBufferPointer { x in
                for a in 0..<n {
                    let v = c * x[a]
                    if v == 0 { continue }
                    let row = a * n
                    for b in 0...a { h[row + b] += v * x[b] }
                }
            }
        }
    }

    /// Cholesky, for a symmetric positive matrix given by its lower triangle.
    static func solve(_ lower: [Double], _ rhs: [[Double]], _ n: Int) -> [[Double]]? {
        var l = lower
        for j in 0..<n {
            var d = l[j * n + j]
            for k in 0..<j { d -= l[j * n + k] * l[j * n + k] }
            guard d > 0, d.isFinite else { return nil }
            let s = d.squareRoot()
            l[j * n + j] = s
            for i in (j + 1)..<max(n, j + 1) {
                var v = l[i * n + j]
                for k in 0..<j { v -= l[i * n + k] * l[j * n + k] }
                l[i * n + j] = v / s
            }
        }
        return rhs.map { b in
            var y = b
            for i in 0..<n {
                for k in 0..<i { y[i] -= l[i * n + k] * y[k] }
                y[i] /= l[i * n + i]
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                for k in (i + 1)..<max(n, i + 1) { y[i] -= l[k * n + i] * y[k] }
                y[i] /= l[i * n + i]
            }
            return y
        }
    }
}

func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }

/// Linear interpolation between the two nearest sorted values.
func quantile(_ v: [Double], _ q: Double) -> Double {
    guard !v.isEmpty else { return 0 }
    let s = v.sorted(), p = q * Double(s.count - 1), i = Int(p)
    return i + 1 < s.count ? s[i] + (s[i + 1] - s[i]) * (p - Double(i)) : s[i]
}
