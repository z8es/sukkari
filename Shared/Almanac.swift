import Foundation

/// One day from midnight, as the widgets draw it.
struct DayStrip: Codable, Equatable, Hashable {
    static let quarters = 96

    var start: Date
    /// One digit per quarter hour: 0 no reading, 1 under 54, 2 under 70, 3 in range, 4 above 180, 5 above 250.
    /// The most serious reading of a quarter decides it, so a short low never disappears.
    var cells: String
    /// Percent of the day's readings between 70 and 180.
    var inRange: Int
    var mean: Int
    /// Lasting lows that began this day.
    var lows: Int
    var lowest: Int
    var doses = 0
    var units = 0

    /// Neighbouring quarters in the same zone, joined. Nil is a time without readings.
    struct Stretch: Equatable, Hashable { var zone: Zone?; var from: Int; var to: Int }

    var stretches: [Stretch] {
        var out: [Stretch] = []
        for (i, c) in cells.enumerated() {
            let zone: Zone?
            switch c {
            case "1", "2": zone = .low
            case "3": zone = .inRange
            case "4", "5": zone = .high
            default: zone = nil
            }
            if let last = out.last, last.zone == zone { out[out.count - 1].to = i + 1 } else { out.append(Stretch(zone: zone, from: i, to: i + 1)) }
        }
        return out
    }

    var hasLow: Bool { cells.contains("1") || cells.contains("2") }
}

/// What moves slower than a reading: days, nights and weeks. The app rewrites it at most once an hour.
struct Almanac: Codable, Equatable {
    struct Night: Codable, Equatable, Hashable {
        /// Midnight at the start of the morning it ended on.
        var morning: Date
        var lowest: Int
        var lowestAt: Date
        var lows: Int
        /// False for the night that is still running.
        var isOver = true
    }

    struct Band: Codable, Equatable, Hashable { var minute: Int; var low: Int; var mid: Int; var high: Int }
    struct A1c: Codable, Equatable { var value: Double; var before: Double?; var days: Int; var isReady: Bool }

    var made: Date
    /// Up to thirteen days before today, oldest first.
    var days: [DayStrip] = []
    /// Up to seven nights, oldest first.
    var nights: [Night] = []
    /// The latest night's readings by the quarter hour, from bedtime; 0 where there is none.
    var nightLine: [Int] = []
    var bedtime = 60
    /// The typical day by the half hour: the middle half of the last thirty days and its median.
    var typical: [Band] = []
    var a1c: A1c?
    /// Mean glucose of the last twelve weeks, oldest first; 0 where a week has too few readings.
    var weeks: [Int] = []

    static let empty = Almanac(made: .distantPast)

    /// The usual value at this time of day.
    func usual(at date: Date, calendar: Calendar = .current) -> Band? {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let minute = ((c.hour ?? 0) * 60 + (c.minute ?? 0)) / 30 * 30
        return typical.first { $0.minute == minute }
    }
}

/// Every widget, by how fast what it shows goes out of date.
enum WidgetKind: String, CaseIterable {
    // With every reading.
    case glance, dose, pad, hour, profile, board
    // With the hours.
    case today, typical, night
    // With the days, or only with a dose.
    case countdown, week, a1c, sensor

    static let readings: [WidgetKind] = [.glance, .dose, .pad, .hour, .profile, .board]
    static let hours: [WidgetKind] = [.today, .typical, .night]
    static let days: [WidgetKind] = [.week, .a1c, .sensor]

    /// When this widget's picture changes by itself, with no new reading: an ageing number, a countdown, the hand of the clock.
    func times(_ s: Snapshot, now: Date, calendar: Calendar = .current) -> [Date] {
        var t = [now]
        let ends = s.doses.map { $0.date.addingTimeInterval(Double(s.doseMinutes) * 60) }
        func every(_ minutes: Double, until end: Date) {
            var next = now.addingTimeInterval(minutes * 60)
            while next < end, t.count < 60 { t.append(next); next = next.addingTimeInterval(minutes * 60) }
        }
        switch self {
        case .glance, .dose, .pad, .hour, .profile, .board:
            // The undo button lasts five minutes, a half-chosen number ten.
            t += [now.addingTimeInterval(301), now.addingTimeInterval(601)]
            if let d = s.date {
                t += [ReadingLog.staleAfter, ReadingLog.goneAfter].map { d.addingTimeInterval($0) }
            }
            t += ends
        case .countdown:
            if let last = ends.max() { every(5, until: last); t.append(last) }
        case .today, .typical:
            every(15, until: now.addingTimeInterval(4 * 3600))
        case .night:
            every(30, until: now.addingTimeInterval(8 * 3600))
        case .sensor:
            every(60, until: now.addingTimeInterval(24 * 3600))
        case .week, .a1c:
            break
        }
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) { t.append(midnight) }
        return Array(Set(t.filter { $0 >= now })).sorted()
    }
}
