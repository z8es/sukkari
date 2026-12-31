import Foundation

/// What the app has learned about one person, on top of the general forecast.
struct PersonalModel: Codable, Equatable {
    var soon: [Double]
    var hour: [Double]
    /// One set of weights per forecast step.
    var path: [[Double]]
    /// How much wider or narrower this person's band is, per step, below and above the middle.
    var spreadDown: [Double]
    var spreadUp: [Double]
    var threshold: Double
    var trainedAt: Date
    var days: Double
    var report: Report
    /// The same test for each of the three settings, so that the choice between them can be an informed one.
    var choices: [String: Report]?

    /// Measured on the most recent days, which the measured version had not learned from.
    struct Report: Codable, Equatable {
        var lows = 0
        var warned = 0
        var medianLead = 0
        var extraPerDay = 0.0
        var testDays = 0.0
        /// Average miss at 30 minutes, before and after learning, in mg/dL.
        var missBefore = 0.0
        var missAfter = 0.0
    }

    static func features(hidden: [Double], date: Date, doses: [Dose], calendar: Calendar = .current) -> [Double] {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hours: Int = c.hour ?? 0, minutes: Int = c.minute ?? 0, seconds: Int = c.second ?? 0
        let s = Double(hours * 3600 + minutes * 60 + seconds)
        let a: Double = 2 * Double.pi * s / 86400
        var x: [Double] = [1]
        x.append(contentsOf: hidden)
        x.append(sin(a))
        x.append(cos(a))
        x.append(sin(2 * a))
        x.append(cos(2 * a))
        x.append(contentsOf: DoseShape.features(at: date, doses: doses))
        return x
    }

    static let featureCount = 1 + Forecaster.hiddenSize + 4 + DoseShape.peaks.count
}

/// The next hour, for one moment.
struct Forecast: Equatable {
    var made: Date
    var from: Double
    var middle: [Double]
    var lower: [Double]
    var upper: [Double]
    /// Chance of a lasting low within 30 and 60 minutes.
    var lowSoon: Double
    var lowHour: Double

    func date(_ step: Int) -> Date { made.addingTimeInterval(Double(step + 1) * 300) }

    /// Minutes until the middle path goes under 70, when it does.
    var minutesToLow: Int? { middle.firstIndex { $0 < 70 }.map { ($0 + 1) * 5 } }

    static func make(window: [Double], date: Date, doses: [Dose], model: PersonalModel?, forecaster: Forecaster = .shared,
                     calendar: Calendar = .current) -> Forecast {
        let o = forecaster.run(window)
        var f = Forecast(made: date, from: window[0], middle: o.middle, lower: o.lower, upper: o.upper,
                         lowSoon: sigmoid(o.lowSoonLogit), lowHour: sigmoid(o.lowHourLogit))
        if let m = model {
            let x = PersonalModel.features(hidden: o.hidden, date: date, doses: doses, calendar: calendar)
            f.lowSoon = sigmoid(o.lowSoonLogit + dot(m.soon, x))
            f.lowHour = sigmoid(o.lowHourLogit + dot(m.hour, x))
            for k in 0..<Forecaster.steps {
                let mid = o.middle[k] + dot(m.path[k], x)
                f.middle[k] = mid
                f.lower[k] = mid - (o.middle[k] - o.lower[k]) * m.spreadDown[k]
                f.upper[k] = mid + (o.upper[k] - o.middle[k]) * m.spreadUp[k]
            }
        }
        for k in 0..<Forecaster.steps {
            f.middle[k] = min(max(f.middle[k], 39), 401)
            f.lower[k] = min(max(f.lower[k], 39), f.middle[k])
            f.upper[k] = max(min(f.upper[k], 401), f.middle[k])
        }
        return f
    }
}

func dot(_ a: [Double], _ b: [Double]) -> Double {
    precondition(a.count == b.count)
    var s = 0.0
    a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in for i in 0..<a.count { s += a[i] * b[i] } } }
    return s
}
