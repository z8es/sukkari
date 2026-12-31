import Foundation

/// One reading, exactly as the sensor sent it. mg/dL, never smoothed or recalculated.
struct GlucoseReading: Codable, Hashable, Identifiable {
    let date: Date
    let mgdl: Int
    /// mg/dL per minute, from the sensor. Nil when the sensor has no rate yet, and for imported history.
    var rate: Double?

    var id: Date { date }

    /// Dexcom shows LOW below 40 and HIGH above 400 instead of a number.
    static func display(_ mgdl: Int) -> String {
        if mgdl < 40 { return "LOW" }
        if mgdl > 400 { return "HIGH" }
        return String(mgdl)
    }

    var display: String { Self.display(mgdl) }
    var zone: Zone { Zone(mgdl) }
}

enum Zone: String, Codable {
    case low, inRange, high

    init(_ mgdl: Int) { self = mgdl < 70 ? .low : mgdl > 180 ? .high : .inRange }

    var label: String {
        switch self {
        case .low: return "منخفض"
        case .inRange: return "ضمن النطاق"
        case .high: return "مرتفع"
        }
    }
}

enum Trend: String, Codable, Equatable {
    case fallingFast, falling, fallingSlowly, steady, risingSlowly, rising, risingFast

    /// The bands G7SensorKit uses for the G7's own arrows.
    init?(rate: Double?) {
        guard let rate else { return nil }
        switch rate {
        case ...(-3): self = .fallingFast
        case ...(-2): self = .falling
        case ...(-1): self = .fallingSlowly
        case ..<1: self = .steady
        case ..<2: self = .risingSlowly
        case ..<3: self = .rising
        default: self = .risingFast
        }
    }

    /// The arrow is the same shape in every language, so it is never mirrored.
    var symbol: String {
        switch self {
        case .fallingFast, .falling: return "arrow.down"
        case .fallingSlowly: return "arrow.down.right"
        case .steady: return "arrow.right"
        case .risingSlowly: return "arrow.up.right"
        case .rising, .risingFast: return "arrow.up"
        }
    }

    var isDouble: Bool { self == .fallingFast || self == .risingFast }
    /// Two or more mg/dL a minute, either way.
    var isFast: Bool { [.fallingFast, .falling, .rising, .risingFast].contains(self) }

    var label: String {
        switch self {
        case .fallingFast: return "ينخفض بسرعة كبيرة"
        case .falling: return "ينخفض بسرعة"
        case .fallingSlowly: return "ينخفض"
        case .steady: return "مستقر"
        case .risingSlowly: return "يرتفع"
        case .rising: return "يرتفع بسرعة"
        case .risingFast: return "يرتفع بسرعة كبيرة"
        }
    }
}

/// A rapid-acting dose. In this app a logged dose also marks a meal.
struct Dose: Codable, Hashable, Identifiable {
    enum Source: Int, Codable { case app = 0, widget = 1, clarity = 2 }

    var id: UUID = UUID()
    var date: Date
    var units: Int
    var source: Source = .app
}

/// Merging and ageing rules, kept free of Bluetooth and UI so they can be tested.
enum ReadingLog {
    static let interval: TimeInterval = 5 * 60
    /// Two missed readings. Past this the number is hidden: an old number must not pass for a live one.
    static let staleAfter: TimeInterval = 11 * 60
    /// On a widget, which iOS refreshes when it chooses, an older number stays this long beside its time.
    static let goneAfter: TimeInterval = 30 * 60

    /// Readings are 5 minutes apart, so two within 2 minutes are the same one (live and backfilled).
    static func merge(_ old: [GlucoseReading], with new: [GlucoseReading], now: Date) -> [GlucoseReading] {
        var result: [GlucoseReading] = []
        result.reserveCapacity(old.count + new.count)
        // Existing entries sort first on a tie, and the first one seen is kept.
        let tagged = old.map { ($0, 0) } + new.map { ($0, 1) }
        for (reading, _) in tagged.sorted(by: { ($0.0.date, $0.1) < ($1.0.date, $1.1) }) {
            guard reading.date < now.addingTimeInterval(120) else { continue }
            if let last = result.last, reading.date.timeIntervalSince(last.date) < 120 { continue }
            result.append(reading)
        }
        return result
    }

    static func isLive(_ date: Date, now: Date) -> Bool { now.timeIntervalSince(date) < staleAfter }
}

enum Say {
    /// "قبل 8 دقائق", with Arabic number agreement.
    static func ago(_ date: Date, now: Date) -> String {
        let m = max(0, Int(now.timeIntervalSince(date) / 60))
        return m < 1 ? "الآن" : "قبل " + duration(minutes: m)
    }

    /// "قبل 12 د" or "قبل ساعة و22 د", where there is little room.
    static func agoShort(_ date: Date, now: Date) -> String {
        let m = max(0, Int(now.timeIntervalSince(date) / 60)), r = m % 60
        if m < 1 { return "الآن" }
        if m < 60 { return "قبل \(m) د" }
        return "قبل " + duration(minutes: m - r) + (r == 0 ? "" : " و\(r) د")
    }

    static func duration(minutes m: Int) -> String {
        if m >= 60 {
            let h = m / 60, r = m % 60
            let hours = h == 1 ? "ساعة" : h == 2 ? "ساعتين" : h <= 10 ? "\(h) ساعات" : "\(h) ساعة"
            return r == 0 ? hours : hours + " و" + short(r)
        }
        return short(m)
    }

    private static func short(_ m: Int) -> String {
        switch m {
        case 1: return "دقيقة"
        case 2: return "دقيقتين"
        case 3...10: return "\(m) دقائق"
        default: return "\(m) دقيقة"
        }
    }

    /// Arabic counting: one, two, 3 to 10, then 11 and up; whole hundreds take the plain singular.
    static func count(_ n: Int, _ one: String, _ two: String, _ few: String, _ many: String, _ hundred: String) -> String {
        switch n {
        case 1: return one
        case 2: return two
        default:
            let r = n % 100
            if n > 0, r < 3 { return "\(n) \(hundred)" }
            return "\(n) \((3...10).contains(r) ? few : many)"
        }
    }

    /// "وحدتين" after a verb or a noun, as in "جرعة وحدتين"; "وحدتان" when the units are what the sentence is about.
    static func units(_ n: Int, subject: Bool = false) -> String { count(n, "وحدة", subject ? "وحدتان" : "وحدتين", "وحدات", "وحدة", "وحدة") }
    static func days(_ n: Int, subject: Bool = false) -> String { count(n, "يوم", subject ? "يومان" : "يومين", "أيام", "يوماً", "يوم") }
    static func nights(_ n: Int) -> String { count(n, "ليلة", "ليلتين", "ليالٍ", "ليلة", "ليلة") }
    static func lows(_ n: Int, subject: Bool = false) -> String { count(n, "هبوط", subject ? "هبوطان" : "هبوطين", "هبوطات", "هبوطاً", "هبوط") }
    static func doses(_ n: Int) -> String { count(n, "جرعة", "جرعتان", "جرعات", "جرعة", "جرعة") }
    static func readings(_ n: Int) -> String { count(n, "قراءة", "قراءتان", "قراءات", "قراءة", "قراءة") }
    static func shots(_ n: Int, subject: Bool = false) -> String { count(n, subject ? "إبرة" : "إبرة واحدة", subject ? "إبرتان" : "إبرتين", "إبر", "إبرة", "إبرة") }
    /// One decimal, and none where it would be zero: "25.2", "4".
    static func decimal(_ x: Double) -> String { let r = (x * 10).rounded() / 10; return r == r.rounded() ? "\(Int(r))" : String(format: "%.1f", r) }

    /// A risk, rounded to 5 because the estimate is no finer than that.
    static func percent(_ p: Double) -> String { "\(min(95, max(5, Int((p * 20).rounded()) * 5)))%" }

    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    /// The clock without morning or evening, where the hour around it already says which.
    static func time(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let h = (c.hour ?? 0) % 12, m = c.minute ?? 0
        return "\(h == 0 ? 12 : h):" + (m < 10 ? "0" : "") + "\(m)"
    }

    /// A time of day given in minutes after midnight.
    static func clock(minute: Int) -> String {
        let h = (minute / 60) % 24, m = minute % 60, twelve = h % 12 == 0 ? 12 : h % 12
        return (m == 0 ? "\(twelve)" : String(format: "%d:%02d", twelve, m)) + (h < 12 ? " ص" : " م")
    }

    /// Hours and minutes left, as "1:38". Rounded up, so it never says less than is left.
    static func left(_ t: TimeInterval) -> String {
        let m = max(0, Int((t / 60).rounded(.up)))
        return "\(m / 60):" + (m % 60 < 10 ? "0" : "") + "\(m % 60)"
    }

    /// Parts of one Arabic line. A Text made only of inserted values has no direction of its own and iOS lays it out from
    /// the left, which turns "الساعة 11:04 ص" around; a plain string takes its direction from its first Arabic letter.
    static func line(_ parts: String...) -> String { parts.joined(separator: " ") }

    /// Whole days while two or more are left, then hours.
    static func span(_ t: TimeInterval) -> String {
        let h = max(0, Int(t / 3600))
        if h >= 48 { return days(h / 24, subject: true) }
        return h < 1 ? "أقل من ساعة" : count(h, "ساعة", "ساعتان", "ساعات", "ساعة", "ساعة")
    }

    static func weekday(_ date: Date, now: Date = Date()) -> String {
        let c = Calendar.current
        switch c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: date)).day {
        case 0: return "اليوم"
        case 1: return "غداً"
        case -1: return "أمس"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian")
            f.dateFormat = "EEEE"
            return f.string(from: date)
        }
    }

    static func day(_ date: Date, now: Date = Date()) -> String {
        let c = Calendar.current
        if c.isDate(date, inSameDayAs: now) { return "اليوم" }
        if let y = c.date(byAdding: .day, value: -1, to: now), c.isDate(date, inSameDayAs: y) { return "أمس" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: date)
    }
}
