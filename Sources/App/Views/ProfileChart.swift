import SwiftUI
import Charts

/// The chart of the first screen: the drawing, the forecast it shows, the reading under a finger, and the doses, which open where they stand.
struct ProfileChart: View {
    @EnvironmentObject private var model: AppModel
    var readings: [GlucoseReading]
    var forecast: Forecast?
    var doses: [Dose]
    var now: Date
    var span = ChartHours.three
    @State private var touched: Date?
    /// The dose in the open bubble, as it stands there; it is saved when the bubble closes.
    @State private var held: Dose?
    @State private var spot = CGPoint.zero
    @State private var isOpen = false

    var body: some View {
        let start = Profile.start(now, span), shown = readings.filter { $0.date >= start.addingTimeInterval(-300) && $0.date <= now.addingTimeInterval(60) }, ahead = steps(from: shown.last)
        let drawing = Profile(readings: shown, ahead: ahead, doses: doses.map { $0.id == held?.id ? held! : $0 }, drawsDoses: false, now: now, span: span, touched: touched.flatMap { nearest($0, shown) })
        drawing
            .overlay { finger(start...Profile.end(now, isAhead: !ahead.isEmpty)) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("منحنى السكر لآخر \(span.label) والساعة القادمة")
            .overlay { GeometryReader { g in flags(drawing.lay(g.size).1) } }
            .environment(\.layoutDirection, .leftToRight)
            #if DEBUG
            .task { if Demo.has("touched") { touched = now.addingTimeInterval(-80 * 60) } }
            #endif
    }

    private func flags(_ all: [Profile.Flag]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(all) { f in
                Button { open(f) } label: {
                    DoseFlag(units: f.dose.units, size: Profile.flag)
                        .scaleEffect(held?.id == f.id ? 1.35 : 1)
                        .frame(width: reach(f, all).width, height: reach(f, all).height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: f.x, y: f.y)
                .accessibilityLabel("جرعة \(Say.units(f.dose.units))، \(Say.clock(f.dose.date))")
            }
            // The bubble hangs from where the dose stood when it was touched, so that it does not slide away as the time changes.
            Color.clear.frame(width: 2, height: Profile.flag + 8)
                .popover(isPresented: Binding(get: { isOpen }, set: { if !$0 { close() } })) {
                    if held != nil { DoseBubble(dose: Binding(get: { held ?? Dose(date: now, units: 1) }, set: { d in withAnimation(.snappy(duration: 0.2)) { held = d } })) { remove() } }
                }
                .position(spot)
        }
    }

    /// As much room as a finger wants, but never over a neighbour.
    private func reach(_ f: Profile.Flag, _ all: [Profile.Flag]) -> CGSize {
        let others = all.filter { $0.id != f.id && abs($0.x - f.x) < 44 }
        let beside = others.filter { $0.step == f.step }.map { abs($0.x - f.x) }.min() ?? 44
        return CGSize(width: min(44, beside), height: others.contains { $0.step != f.step } ? 27 : 44)
    }

    private func open(_ f: Profile.Flag) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        spot = CGPoint(x: f.x, y: f.y)
        withAnimation(.snappy(duration: 0.2)) { held = f.dose }
        Task { @MainActor in isOpen = true }
    }

    private func close() {
        isOpen = false
        if let held, let was = doses.first(where: { $0.id == held.id }), was != held { model.change(held) }
        withAnimation(.snappy(duration: 0.2)) { held = nil }
    }

    private func remove() {
        guard let id = held?.id else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        isOpen = false
        held = nil
        model.remove(id)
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
        return f.middle.indices.filter { $0 % 2 == 1 && f.date($0) > last.date }.map { .init(date: f.date($0), mid: f.middle[$0]) }
    }

    private func nearest(_ t: Date, _ r: [GlucoseReading]) -> GlucoseReading? { r.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) } }
}
