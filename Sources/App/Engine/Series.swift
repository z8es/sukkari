import Foundation

/// A stretch of readings about five minutes apart.
struct Run {
    var dates: [Date]
    var values: [Double]
    var count: Int { values.count }

    /// Splits history into unbroken stretches. One missing reading is filled with the midpoint of its
    /// neighbours; a longer gap starts a new stretch. A value never contains a later reading, so
    /// testing on history sees only what was known at the time.
    static func split(_ readings: [GlucoseReading]) -> [Run] {
        var runs: [Run] = []
        var dates: [Date] = [], values: [Double] = []
        func close() {
            if !values.isEmpty { runs.append(Run(dates: dates, values: values)) }
            dates = []; values = []
        }
        for r in readings {
            let v = Double(min(max(r.mgdl, 39), 401))
            if let last = dates.last {
                let gap = r.date.timeIntervalSince(last)
                if gap < 150 { continue }
                if gap > 750 {
                    close()
                } else if gap > 450 {
                    dates.append(last.addingTimeInterval(gap / 2)); values.append((values[values.count - 1] + v) / 2)
                }
            }
            dates.append(r.date); values.append(v)
        }
        close()
        return runs
    }

    /// The last hour ending at `index`, newest first. Nil before a full hour exists.
    func window(endingAt index: Int) -> [Double]? {
        guard index >= Forecaster.lags - 1, index < count else { return nil }
        return (0..<Forecaster.lags).map { values[index - $0] }
    }

    /// For the live reading only: right after a gap the missing older readings repeat the oldest one known.
    func paddedWindow() -> [Double]? {
        guard count >= 3 else { return nil }
        return (0..<Forecaster.lags).map { values[max(0, count - 1 - $0)] }
    }
}

enum DoseShape {
    /// Peaks, in minutes, of three curves that together can follow how this person's doses really act.
    static let peaks: [Double] = [40, 90, 180]
    static let reach: TimeInterval = 6 * 3600

    static func features(at date: Date, doses: [Dose]) -> [Double] {
        var f = [Double](repeating: 0, count: peaks.count)
        for d in doses {
            let s = date.timeIntervalSince(d.date)
            guard s >= 0, s <= reach else { continue }
            let m = s / 60
            for (i, p) in peaks.enumerated() { f[i] += Double(d.units) / 5 * (m / p) * exp(1 - m / p) }
        }
        return f
    }
}
