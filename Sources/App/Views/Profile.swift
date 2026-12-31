import SwiftUI

/// A small ruler under a chart: a long line with its number centred under it, shorter ones between.
struct Ruler: View {
    var ticks: [Tick]
    var width: CGFloat
    static let height: CGFloat = 30

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { $0.move(to: CGPoint(x: 0, y: 0)); $0.addLine(to: CGPoint(x: width, y: 0)) }.stroke(Theme.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1))
            lines(.short, 4).stroke(Theme.ink.opacity(0.42), style: StrokeStyle(lineWidth: 0.7))
            lines(.middle, 7).stroke(Theme.ink.opacity(0.62), style: StrokeStyle(lineWidth: 1))
            lines(.long, 11).stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.6))
            ForEach(ticks.filter { $0.label != nil }) { t in
                Text(verbatim: t.label ?? "").font(Theme.fixed(13, .medium)).foregroundStyle(Theme.ink).fixedSize().position(x: Self.sharp(t.at, width), y: 21)
            }
        }
        .frame(width: width, height: Self.height)
    }

    private func lines(_ size: Tick.Size, _ length: CGFloat) -> Path {
        Path { path in
            for t in ticks where t.size == size {
                path.move(to: CGPoint(x: Self.sharp(t.at, width), y: 0)); path.addLine(to: CGPoint(x: Self.sharp(t.at, width), y: length))
            }
        }
    }

    /// On a whole pixel, so that a thin line stays thin.
    static func sharp(_ at: Double, _ width: CGFloat) -> CGFloat { (width * CGFloat(at) * 3).rounded() / 3 }
}

/// 70 and 180: the range between them, a line at each, and the two numbers beside the chart.
struct Limits: View {
    var high: CGFloat
    var low: CGFloat
    var width: CGFloat
    /// Room for the numbers.
    static let side: CGFloat = 30

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { $0.addRect(CGRect(x: 0, y: high, width: width, height: low - high)) }.fill(Theme.land.opacity(0.08))
            Path { $0.move(to: CGPoint(x: 0, y: high)); $0.addLine(to: CGPoint(x: width, y: high)) }.stroke(Theme.high.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            Path { $0.move(to: CGPoint(x: 0, y: low)); $0.addLine(to: CGPoint(x: width, y: low)) }.stroke(Theme.low.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            number("180", high)
            number("70", low)
        }
    }

    private func number(_ n: String, _ y: CGFloat) -> some View {
        let x: CGFloat = width + Self.side / 2 + 2
        return Text(verbatim: n).font(Theme.fixed(12)).foregroundStyle(Theme.soft).fixedSize().position(x: x, y: y)
    }
}

/// Where a moment and a value lie on the chart. Readings end at `height`; from there to `base`, where the ruler begins, is the
/// doses' own strip, so that a flag never covers a low.
struct Plane {
    var width: CGFloat
    var height: CGFloat = 1
    var base: CGFloat
    var start: Date
    var end: Date
    var top: Double
    static let floor = 40.0

    func at(_ d: Date) -> Double { d.timeIntervalSince(start) / end.timeIntervalSince(start) }
    func x(_ d: Date) -> CGFloat { width * CGFloat(at(d)) }
    func y(_ v: Double) -> CGFloat {
        let share: Double = (min(max(v, Self.floor), top) - Self.floor) / (top - Self.floor)
        return height * CGFloat(1 - share)
    }
}

/// The last hours and the next one: a dot for every reading, as on the Dexcom screen, and a widening estimate ahead. From each hour
/// that the ruler numbers a thin line goes up to where the readings cross that hour. Drawn by hand, so that all of these meet exactly.
struct Profile: View {
    struct Ahead { var date: Date; var low: Double; var mid: Double; var high: Double }
    private struct Flag: Identifiable { var dose: Dose; var x: CGFloat; var step: Int; var id: UUID { dose.id } }

    var readings: [GlucoseReading]
    var ahead: [Ahead] = []
    var doses: [Dose] = []
    var doseMinutes = 180
    var now: Date
    var span = ChartHours.three
    var touched: GlucoseReading?

    static func start(_ now: Date, _ span: ChartHours) -> Date { now.addingTimeInterval(-Double(span.rawValue) * 3600) }
    static func end(_ now: Date, isAhead: Bool) -> Date { now.addingTimeInterval(isAhead ? 3900 : 600) }

    var body: some View {
        GeometryReader { g in
            let (plane, flags) = lay(g.size)
            let ticks = Tick.clock(from: plane.start, to: plane.end, span.ruler)
            ZStack(alignment: .topLeading) {
                Limits(high: plane.y(180), low: plane.y(70), width: plane.width)
                hours(plane, ticks)
                cone(plane)
                dosing(plane, flags)
                dots(plane)
                Ruler(ticks: ticks, width: plane.width).offset(y: plane.base)
                if let touched { reader(plane, touched) }
            }
        }
        // Time runs left to right, as on the Dexcom screen.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The strip of the doses grows by a step only when two flags would meet.
    private func lay(_ size: CGSize) -> (Plane, [Flag]) {
        let highest: Int = readings.map(\.mgdl).max() ?? 0
        var p = Plane(width: max(1, size.width - Limits.side), base: max(1, size.height - Ruler.height), start: Self.start(now, span),
                      end: Self.end(now, isAhead: !ahead.isEmpty), top: Double(min(405, max(210, highest + 25))))
        let f = flags(p)
        p.height = max(1, p.base - 9 - span.flag - CGFloat(f.map(\.step).max() ?? 0) * span.flag)
        return (p, f)
    }

    /// From each numbered hour up to the readings, and on from there more faintly.
    private func hours(_ p: Plane, _ ticks: [Tick]) -> some View {
        let long = ticks.filter { $0.size == .long }, length = p.end.timeIntervalSince(p.start)
        return ZStack(alignment: .topLeading) {
            Path { path in
                for t in long {
                    let x = Ruler.sharp(t.at, p.width)
                    path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: p.base))
                }
            }
            .stroke(Theme.ink.opacity(0.08), style: StrokeStyle(lineWidth: 1))
            Path { path in
                for t in long {
                    guard let v = readings.value(at: p.start.addingTimeInterval(t.at * length)) else { continue }
                    let x = Ruler.sharp(t.at, p.width)
                    path.move(to: CGPoint(x: x, y: p.base)); path.addLine(to: CGPoint(x: x, y: p.y(v)))
                }
            }
            .stroke(Theme.ink.opacity(0.34), style: StrokeStyle(lineWidth: 1))
        }
    }

    // MARK: The next hour

    private func cone(_ p: Plane) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                guard let first = ahead.first else { return }
                path.move(to: CGPoint(x: p.x(first.date), y: p.y(first.high)))
                for a in ahead.dropFirst() { path.addLine(to: CGPoint(x: p.x(a.date), y: p.y(a.high))) }
                for a in ahead.reversed() { path.addLine(to: CGPoint(x: p.x(a.date), y: p.y(a.low))) }
                path.closeSubpath()
            }
            .fill(Theme.dose.opacity(0.15))
            Path { path in
                guard let first = ahead.first else { return }
                path.move(to: CGPoint(x: p.x(first.date), y: p.y(first.mid)))
                for a in ahead.dropFirst() { path.addLine(to: CGPoint(x: p.x(a.date), y: p.y(a.mid))) }
            }
            .stroke(Theme.dose, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5]))
        }
    }

    // MARK: Doses

    /// Each dose where it was taken; one that would cover the flag before it stands a step higher.
    private func flags(_ p: Plane) -> [Flag] {
        var out: [Flag] = []
        for d in doses.sorted(by: { $0.date < $1.date }) where d.date > p.start && d.date < p.end {
            let x = min(max(p.x(d.date), span.flag / 2), p.width - span.flag / 2)
            var step = 0
            while step < 2, out.contains(where: { $0.step == step && x - $0.x < span.flag + 2 }) { step += 1 }
            out.append(Flag(dose: d, x: x, step: step))
        }
        return out
    }

    /// For as long as a dose works a bar lies on the ruler; where two work at once it is darker.
    private func dosing(_ p: Plane, _ flags: [Flag]) -> some View {
        let works = Double(doseMinutes) * 60, active = doses.filter { $0.date.addingTimeInterval(works) > p.start && $0.date < p.end }
        return ZStack(alignment: .topLeading) {
            ForEach(active) { d in
                let a = max(0, p.x(d.date)), b = min(p.width, p.x(d.date.addingTimeInterval(works)))
                Path { $0.addRect(CGRect(x: a, y: p.base - 6, width: max(1, b - a), height: 6)) }.fill(Theme.dose.opacity(0.28))
            }
            ForEach(flags) { f in
                let x = Ruler.sharp(p.at(f.dose.date), p.width), y = p.base - 8 - span.flag / 2 - CGFloat(f.step) * span.flag
                Path { $0.move(to: CGPoint(x: x, y: y)); $0.addLine(to: CGPoint(x: x, y: p.base)) }.stroke(Theme.dose, style: StrokeStyle(lineWidth: 1.5))
                DoseFlag(units: f.dose.units, size: span.flag).position(x: f.x, y: y)
            }
        }
    }

    // MARK: Readings

    private func dots(_ p: Plane) -> some View {
        let shown = readings.filter { $0.date >= p.start }
        return ZStack(alignment: .topLeading) {
            circles(shown.filter { $0.zone == .inRange }, p).fill(Theme.land)
            circles(shown.filter { $0.zone == .high }, p).fill(Theme.high)
            circles(shown.filter { $0.zone == .low }, p).fill(Theme.low)
            if let last = shown.last {
                circle(last, 14, p).fill(Theme.card)
                circle(last, 10, p).fill(Theme.tint(last.zone))
            }
        }
    }

    private func circles(_ some: [GlucoseReading], _ p: Plane) -> Path {
        Path { path in for r in some { path.addPath(circle(r, span.dot, p)) } }
    }

    private func circle(_ r: GlucoseReading, _ size: CGFloat, _ p: Plane) -> Path {
        Path { $0.addEllipse(in: CGRect(x: p.x(r.date) - size / 2, y: p.y(Double(r.mgdl)) - size / 2, width: size, height: size)) }
    }

    // MARK: Under the finger

    private func reader(_ p: Plane, _ r: GlucoseReading) -> some View {
        let x = p.x(r.date), y = p.y(Double(r.mgdl))
        return ZStack(alignment: .topLeading) {
            Path { $0.move(to: CGPoint(x: x, y: 30)); $0.addLine(to: CGPoint(x: x, y: p.base)) }.stroke(Theme.ink.opacity(0.6), style: StrokeStyle(lineWidth: 1))
            Circle().fill(Theme.card).frame(width: 15, height: 15).position(x: x, y: y)
            Circle().fill(Theme.tint(r.zone)).frame(width: 10, height: 10).position(x: x, y: y)
            HStack(spacing: 6) {
                Text(verbatim: r.display).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
                Text(verbatim: Say.clock(r.date)).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
            }
            .environment(\.layoutDirection, .rightToLeft)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Theme.card, in: Capsule())
            .overlay { Capsule().stroke(Theme.line) }
            .fixedSize()
            .position(x: min(max(x, 62), p.width - 62), y: 16)
        }
    }
}

struct DoseFlag: View {
    var units: Int
    var size: CGFloat = 22
    var body: some View {
        Text(verbatim: "\(units)")
            .font(Theme.fixed(size * 0.6, .bold))
            .foregroundStyle(.white)
            .frame(minWidth: size, minHeight: size - 2)
            .padding(.horizontal, size > 20 ? 2 : 0)
            .background(Theme.dose, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
    }
}
