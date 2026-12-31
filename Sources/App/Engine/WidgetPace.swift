import Foundation

/// iOS lets a widget refresh some 40 to 70 times a day while the app is away, and the sensor makes 288 readings.
/// This spends the refreshes on the readings that change the picture, and otherwise on every third one.
struct WidgetPace: Equatable {
    private struct Shown: Equatable { var mgdl: Int?; var trend: Trend?; var lowAhead: Bool; var at: Date }
    private var shown: Shown?
    private var hoursAt = Date.distantPast

    static let steady: TimeInterval = 14 * 60, asleep: TimeInterval = 29 * 60

    /// The widgets worth refreshing after this reading. With the app on screen every refresh is free.
    mutating func due(_ s: Snapshot, now: Date, inFront: Bool, calendar: Calendar = .current) -> [WidgetKind] {
        var out: [WidgetKind] = []
        if inFront || isNews(s, now: now, calendar: calendar) {
            out += WidgetKind.readings
            shown = Shown(mgdl: s.mgdl, trend: s.trend, lowAhead: s.lowAhead, at: now)
        }
        if inFront || now.timeIntervalSince(hoursAt) >= Self.asleep {
            out += WidgetKind.hours
            hoursAt = now
        }
        return out
    }

    /// Everything was just refreshed for another reason.
    mutating func refreshed(_ s: Snapshot, now: Date) {
        shown = Shown(mgdl: s.mgdl, trend: s.trend, lowAhead: s.lowAhead, at: now)
        hoursAt = now
    }

    private func isNews(_ s: Snapshot, now: Date, calendar: Calendar) -> Bool {
        guard let shown, let was = shown.mgdl, let new = s.mgdl else { return self.shown?.mgdl != s.mgdl || self.shown == nil }
        if Zone(was) != Zone(new) || shown.lowAhead != s.lowAhead || abs(was - new) >= 15 { return true }
        if shown.trend != s.trend, shown.trend?.isFast == true || s.trend?.isFast == true { return true }
        let quiet = calendar.component(.hour, from: now) < 7 && !s.lowAhead && Zone(new) == .inRange
        return now.timeIntervalSince(shown.at) >= (quiet ? Self.asleep : Self.steady)
    }
}
