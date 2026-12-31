import SwiftUI
import Charts

/// The chart of the first screen: the drawing, the forecast it shows, and the reading under a finger.
struct ProfileChart: View {
    var readings: [GlucoseReading]
    var forecast: Forecast?
    var doses: [Dose]
    var doseMinutes: Int
    var now: Date
    var span = ChartHours.three
    @State private var touched: Date?

    var body: some View {
        let start = Profile.start(now, span), shown = readings.filter { $0.date >= start.addingTimeInterval(-300) && $0.date <= now.addingTimeInterval(60) }, ahead = steps(from: shown.last)
        Profile(readings: shown, ahead: ahead, doses: doses, doseMinutes: doseMinutes, now: now, span: span, touched: touched.flatMap { nearest($0, shown) })
            .overlay { finger(start...Profile.end(now, isAhead: !ahead.isEmpty)) }
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("منحنى السكر لآخر \(span.label) والساعة القادمة")
            #if DEBUG
            .task { if Demo.has("touched") { touched = now.addingTimeInterval(-80 * 60) } }
            #endif
    }

    /// An empty chart of the system's over the drawing. It knows how to follow a finger inside a page that scrolls.
    private func finger(_ range: ClosedRange<Date>) -> some View {
        Chart { RuleMark(x: .value("الوقت", now)).foregroundStyle(.clear) }
            .chartXScale(domain: range)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXSelection(value: $touched)
            .padding(.trailing, Limits.side)
            .padding(.bottom, Ruler.height)
    }

    private func steps(from last: GlucoseReading?) -> [Profile.Ahead] {
        guard let f = forecast, let last else { return [] }
        let g = Double(last.mgdl)
        return [.init(date: last.date, low: g, mid: g, high: g)] + f.middle.indices.map { .init(date: f.date($0), low: f.lower[$0], mid: f.middle[$0], high: f.upper[$0]) }
    }

    private func nearest(_ t: Date, _ r: [GlucoseReading]) -> GlucoseReading? { r.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) } }
}
