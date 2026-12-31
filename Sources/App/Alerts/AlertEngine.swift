import Foundation

enum AlertKind: String, Codable, CaseIterable {
    case urgentLow, low, lowSoon, lowEarly, nightRisk, fallingFast, risingNoDose, risingFast, highStuck, recovered, doseEnding, signalLost

    var isLow: Bool { [.urgentLow, .low, .lowSoon, .lowEarly].contains(self) }
}

struct AlertRules: Codable, Equatable {
    var low = 70
    var urgentLow = 55
    var high = 200
    var warnsBeforeLow = true
    var warnsOnRise = true
    var warnsOnFall = true
    var warnsOnHigh = true
    var doseMinutes = 180
    var doseLeadMinutes = 15
    var nightCheck = true
    /// Minutes after midnight. 60 is one in the morning.
    var bedtime = 60
}

struct Alert: Equatable {
    var kind: AlertKind
    var title: String
    var body: String
    var mgdl: Int
}

/// Decides what is worth saying about each new reading, and says it once.
/// Pure state in, alerts out: no clock, no notifications, so every rule can be tested.
struct AlertEngine: Codable, Equatable {
    private var watch = LowWatch()
    private var fired: [String: Date] = [:]
    private var lowSince: Date?
    private var checkedAt: Date?
    private var treatedAt: Date?
    private var urgentSaid = false
    private(set) var lastSeen: Date?

    private static let doseRecent: TimeInterval = 120 * 60
    private static let quietAfterTreating: TimeInterval = 20 * 60

    struct Input {
        /// Oldest first; the last one is the reading being judged. At least the past hour when it exists.
        var readings: [GlucoseReading]
        var doses: [Dose]
        var forecast: Forecast?
        var threshold: Double
        var rules: AlertRules
    }

    private func since(_ kind: AlertKind, _ now: Date) -> TimeInterval {
        fired[kind.rawValue].map { now.timeIntervalSince($0) } ?? .infinity
    }

    /// The person said they have treated the low: stay quiet while the sugar gets to work, then check on them.
    mutating func treated(at date: Date) {
        treatedAt = date
        checkedAt = date
    }

    /// Pressed by mistake: the alarms go on as if nothing had been said.
    mutating func untreated() { treatedAt = nil }

    /// Lets the "rising without a dose" question come back, for "remind me later".
    mutating func askAgain() { fired[AlertKind.risingNoDose.rawValue] = nil }

    mutating func step(_ input: Input) -> [Alert] {
        guard let r = input.readings.last, r.date > (lastSeen ?? .distantPast) else { return [] }
        lastSeen = r.date
        let now = r.date, g = r.mgdl, rules = input.rules
        let past = input.readings.dropLast()
        let rate = Self.rate(input.readings), before = Self.rate(Array(past))
        let change = Self.change(rate)
        let dose = input.doses.last { $0.date <= now.addingTimeInterval(60) }
        let doseAge = dose.map { max(0, now.timeIntervalSince($0.date)) } ?? .infinity
        let active = doseAge < Double(rules.doseMinutes) * 60 ? dose : nil
        let treated = treatedAt.map { now.timeIntervalSince($0) } ?? .infinity
        var out: [Alert] = []
        func say(_ kind: AlertKind, _ title: String, _ body: String) {
            fired[kind.rawValue] = now
            out.append(Alert(kind: kind, title: title, body: body, mgdl: g))
        }
        let shown = GlucoseReading.display(g)

        // Low now.
        if g < rules.low {
            _ = watch.step(glucose: Double(min(g, 69)), lowHour: 1, lowSoon: 1, threshold: input.threshold)
            let first = lowSince == nil
            if first { lowSince = now; checkedAt = now; urgentSaid = false }
            // Once it is clearly climbing, another alarm would only add noise. The word that it is over comes next.
            let climbing = (rate ?? 0) >= 1
            if g < rules.urgentLow {
                // The first time it goes this deep it always sounds, treated or not.
                if !urgentSaid || (since(.urgentLow, now) >= 10 * 60 - 30 && treated >= 15 * 60 - 30 && !climbing) {
                    urgentSaid = true
                    checkedAt = now
                    say(.urgentLow, "هبوط شديد: \(shown)", "خذ سكراً سريعاً الآن حسب خطتك، وأخبر من حولك.")
                }
            } else if first {
                if treated < Self.quietAfterTreating { checkedAt = treatedAt } else {
                    say(.low, "سكرك \(shown)", "تحت \(rules.low)، \(change). خذ سكراً سريعاً حسب خطتك، وسأتابع معك بعد 15 دقيقة.")
                }
            } else if let c = checkedAt, now.timeIntervalSince(c) >= 15 * 60 - 30, !climbing {
                checkedAt = now
                say(.low, "ما زال منخفضاً: \(shown)", "مرّت 15 دقيقة ولم يرتفع بعد. راجع خطة علاج الهبوط.")
            }
            return out
        }

        // Back from a low.
        if let start = lowSince {
            if g >= rules.low + 10 || (g >= rules.low + 5 && (rate ?? 0) >= 1) {
                lowSince = nil
                fired["back"] = now
                say(.recovered, "رجع سكرك \(shown)", "انتهى الهبوط بعد \(Say.duration(minutes: max(5, Int(now.timeIntervalSince(start) / 60)))).")
            }
        }
        let wasLow = lowSince != nil || now.timeIntervalSince(fired["back"] ?? .distantPast) < 45 * 60

        // Low ahead.
        if let f = input.forecast {
            let signal = watch.step(glucose: Double(g), lowHour: f.lowHour, lowSoon: f.lowSoon, threshold: input.threshold)
            if rules.warnsBeforeLow, treated >= Self.quietAfterTreating, let signal {
                var why = ["سكرك \(shown)، \(change)."]
                if let m = f.minutesToLow {
                    why.append("المتوقع تحت 70 بعد \(Say.duration(minutes: m)) تقريباً.")
                } else {
                    why.append("احتمال النزول تحت 70 خلال ساعة: \(Say.percent(f.lowHour)).")
                }
                if let active { why.append("جرعة \(Say.units(active.units)) \(Say.ago(active.date, now: now)) ما زالت تعمل.") }
                say(signal == .soon ? .lowSoon : .lowEarly, signal == .soon ? "هبوط قريب" : "قد ينخفض سكرك", why.joined(separator: " "))
            }
        }

        // Falling fast, unless a low warning has just said more.
        if rules.warnsOnFall, let rate, g <= 220, treated >= Self.quietAfterTreating, rate <= -3 || (rate <= -2 && (before ?? 0) <= -1.5),
           min(since(.lowSoon, now), since(.lowEarly, now)) >= 20 * 60, since(.fallingFast, now) >= 45 * 60 {
            let end = input.forecast.map { " المتوقع بعد نصف ساعة: \(Int($0.middle[5].rounded()))." } ?? ""
            say(.fallingFast, "ينخفض بسرعة", "سكرك \(shown)، \(change).\(end)")
        }

        // Rising.
        let climb = g - (input.readings.filter { now.timeIntervalSince($0.date) <= 45 * 60 }.map(\.mgdl).min() ?? g)
        let fast = rate.map { $0 >= 3 || ($0 >= 2 && (before ?? 0) >= 1.5) } ?? false
        if rules.warnsOnRise {
            if doseAge >= Self.doseRecent, !wasLow, g >= 110, fast || (climb >= 35 && (rate ?? 0) >= 1), since(.risingNoDose, now) >= 90 * 60 {
                say(.risingNoDose, "ارتفاع بلا جرعة مسجلة", "سكرك \(shown)، \(change). هل أخذت جرعتك؟")
            } else if fast, g >= 140, since(.risingFast, now) >= 60 * 60, since(.risingNoDose, now) >= 60 * 60 {
                let context: String
                if wasLow { context = "هذا بعد الهبوط الأخير." }
                else if let dose, doseAge < Self.doseRecent { context = "جرعة \(Say.units(dose.units)) \(Say.ago(dose.date, now: now)) بدأت تعمل." }
                else { context = "" }
                say(.risingFast, "يرتفع بسرعة", "سكرك \(shown)، \(change). \(context)".trimmingCharacters(in: .whitespaces))
            }
        }

        // Stuck high for an hour.
        let hour = input.readings.filter { now.timeIntervalSince($0.date) <= 62 * 60 }
        if rules.warnsOnHigh, hour.count >= 11, hour.allSatisfy({ $0.mgdl >= rules.high }), (rate ?? 0) > -1, since(.highStuck, now) >= 120 * 60 {
            var body = active.map { "آخر جرعة \(Say.units($0.units)) \(Say.ago($0.date, now: now)) وما زالت تعمل." } ?? "لا توجد جرعة مسجلة خلال آخر \(Say.duration(minutes: rules.doseMinutes))."
            if g >= 250 { body += " إذا بقي فوق 250 فافحص الكيتون حسب خطتك." }
            say(.highStuck, "مرتفع منذ ساعة: \(shown)", body)
        }
        return out
    }

    /// The sensor's own rate, or the slope of the last 15 minutes when it has none.
    static func rate(_ r: [GlucoseReading]) -> Double? {
        guard let last = r.last else { return nil }
        if let rate = last.rate { return rate }
        guard r.count >= 4 else { return nil }
        let a = r[r.count - 4], minutes = last.date.timeIntervalSince(a.date) / 60
        guard (12...22).contains(minutes) else { return nil }
        return Double(last.mgdl - a.mgdl) / minutes
    }

    static func change(_ rate: Double?) -> String {
        guard let rate else { return "بلا اتجاه بعد" }
        if abs(rate) < 0.5 { return "مستقر" }
        let speed = String(format: "%.1f", abs(rate))
        return rate > 0 ? "يرتفع \(speed) في الدقيقة" : "ينخفض \(speed) في الدقيقة"
    }
}
