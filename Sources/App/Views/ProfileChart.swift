import SwiftUI
import Charts

/// How far back the chart looks.
enum ChartHours: Int, CaseIterable, Identifiable {
    case three = 3, six = 6, twelve = 12, day = 24
    var id: Int { rawValue }
    var label: String { rawValue < 11 ? "\(rawValue) ساعات" : "\(rawValue) ساعة" }
    /// The dots shrink as more of them share the width: one every five minutes, 36 to 288 of them.
    var dot: CGFloat { self == .three ? 30 : self == .six ? 19 : self == .twelve ? 10 : 6 }
    var stride: Int { self == .three ? 1 : self == .six ? 2 : self == .twelve ? 3 : 6 }
}

/// The last hours and the next one: a dot for every reading, as on the Dexcom screen, over a faint ground, and a
/// widening estimate ahead. Doses stand on the baseline for as long as they work.
struct ProfileChart: View {
    var readings: [GlucoseReading]
    var forecast: Forecast?
    var doses: [Dose]
    var doseMinutes: Int
    var now: Date
    var span = ChartHours.three
    @State private var touched: Date?

    private static let bottom = 36.0

    private struct Piece: Identifiable { var id: Int; var points: [GlucoseReading] }
    private struct Step: Identifiable { var id: Int; var date: Date; var low: Double; var mid: Double; var high: Double }

    private var start: Date { now.addingTimeInterval(-Double(span.rawValue) * 3600) }
    private var end: Date { now.addingTimeInterval(forecast == nil ? 600 : 3900) }

    var body: some View {
        let shown = readings.filter { $0.date >= start.addingTimeInterval(-300) }
        let top = Double(min(405, max(210, (shown.map(\.mgdl).max() ?? 0) + 25)))
        Chart {
            band
            ground(pieces(shown), top)
            ahead(shown.last, top)
            marks(shown, top)
            doseMarks
            reader(shown)
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: Self.bottom...top)
        .chartXSelection(value: $touched)
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [70.0, 180.0]) { v in
                AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0))").font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: span.stride)) { v in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel(anchor: .top) {
                    if let d = v.as(Date.self) { Text(Say.clock(d)).font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft) }
                }
            }
        }
        // Time runs left to right, as on the Dexcom screen.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel("منحنى السكر لآخر \(span.label) والساعة القادمة")
    }

    @ChartContentBuilder private var band: some ChartContent {
        RectangleMark(yStart: .value("من", 70.0), yEnd: .value("إلى", 180.0)).foregroundStyle(Theme.land.opacity(0.07))
        RuleMark(y: .value("حد الهبوط", 70.0)).lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4])).foregroundStyle(Theme.low.opacity(0.75))
    }

    @ChartContentBuilder private func ground(_ pieces: [Piece], _ top: Double) -> some ChartContent {
        ForEach(pieces) { piece in
            ForEach(piece.points) { p in
                AreaMark(x: .value("الوقت", p.date), yStart: .value("الأرض", Self.bottom), yEnd: .value("السكر", clamp(p.mgdl, top)), series: .value("جزء", "a\(piece.id)"))
                    .foregroundStyle(LinearGradient(colors: [Theme.land.opacity(0.13), Theme.land.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
        }
    }

    @ChartContentBuilder private func marks(_ shown: [GlucoseReading], _ top: Double) -> some ChartContent {
        ForEach(shown) { r in
            PointMark(x: .value("الوقت", r.date), y: .value("السكر", clamp(r.mgdl, top))).symbolSize(span.dot).foregroundStyle(Theme.tint(r.zone))
        }
        if let last = shown.last {
            PointMark(x: .value("الوقت", last.date), y: .value("السكر", clamp(last.mgdl, top))).symbolSize(150).foregroundStyle(Theme.card)
            PointMark(x: .value("الوقت", last.date), y: .value("السكر", clamp(last.mgdl, top))).symbolSize(80).foregroundStyle(Theme.tint(last.zone))
        }
    }

    @ChartContentBuilder private func ahead(_ last: GlucoseReading?, _ top: Double) -> some ChartContent {
        let steps = cone(from: last, top)
        ForEach(steps) { s in
            AreaMark(x: .value("الوقت", s.date), yStart: .value("أدنى", s.low), yEnd: .value("أعلى", s.high), series: .value("جزء", "cone"))
                .foregroundStyle(Theme.dose.opacity(0.16))
                .interpolationMethod(.monotone)
        }
        ForEach(steps) { s in
            LineMark(x: .value("الوقت", s.date), y: .value("المتوقع", s.mid), series: .value("جزء", "middle"))
                .foregroundStyle(Theme.dose)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
                .interpolationMethod(.monotone)
        }
    }

    @ChartContentBuilder private var doseMarks: some ChartContent {
        let span = Double(doseMinutes) * 60
        ForEach(doses.filter { $0.date > start.addingTimeInterval(-span) && $0.date < end }) { d in
            RectangleMark(xStart: .value("بداية", max(d.date, start)), xEnd: .value("نهاية", min(d.date.addingTimeInterval(span), end)),
                          yStart: .value("أسفل", Self.bottom), yEnd: .value("أعلى", Self.bottom + 5))
                .foregroundStyle(Theme.dose.opacity(0.35))
        }
        ForEach(doses.filter { $0.date > start && $0.date < end }) { d in
            PointMark(x: .value("الوقت", d.date), y: .value("الجرعة", Self.bottom + 2.5)).symbolSize(0)
                .annotation(position: .top, spacing: 2) { DoseFlag(units: d.units) }
        }
    }

    @ChartContentBuilder private func reader(_ shown: [GlucoseReading]) -> some ChartContent {
        if let t = touched, let r = nearest(t, shown) {
            RuleMark(x: .value("الوقت", r.date)).foregroundStyle(Theme.soft.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                    HStack(spacing: 6) {
                        Text(r.display).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
                        Text(Say.clock(r.date)).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.card, in: Capsule())
                    .overlay(Capsule().stroke(Theme.line))
                }
        }
    }

    private func clamp(_ v: Int, _ top: Double) -> Double { min(max(Double(v), 40), top) }

    private func cone(from last: GlucoseReading?, _ top: Double) -> [Step] {
        guard let f = forecast, let last else { return [] }
        let g = clamp(last.mgdl, top)
        func fit(_ v: Double) -> Double { min(max(v, Self.bottom), top) }
        return [Step(id: 0, date: last.date, low: g, mid: g, high: g)]
            + f.middle.indices.map { Step(id: $0 + 1, date: f.date($0), low: fit(f.lower[$0]), mid: fit(f.middle[$0]), high: fit(f.upper[$0])) }
    }

    /// A gap in the readings stays a gap in the line.
    private func pieces(_ r: [GlucoseReading]) -> [Piece] {
        var out: [Piece] = []
        for x in r {
            if let last = out.last?.points.last, x.date.timeIntervalSince(last.date) < 16 * 60 { out[out.count - 1].points.append(x) } else { out.append(Piece(id: out.count, points: [x])) }
        }
        return out
    }

    private func nearest(_ t: Date, _ r: [GlucoseReading]) -> GlucoseReading? { r.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) } }
}

struct DoseFlag: View {
    var units: Int
    var body: some View {
        Text("\(units)")
            .font(Theme.fixed(13, .bold))
            .foregroundStyle(.white)
            .frame(minWidth: 22, minHeight: 20)
            .padding(.horizontal, 2)
            .background(Theme.dose, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
