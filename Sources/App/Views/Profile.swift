import SwiftUI

/// A small ruler under a chart: a long line with its number centred under it, shorter ones between.
struct Ruler: View {
    var ticks: [Tick]
    var width: CGFloat
    static let height: CGFloat = 28

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { $0.move(to: CGPoint(x: 0, y: 0)); $0.addLine(to: CGPoint(x: width, y: 0)) }.stroke(Theme.ink.opacity(0.2), style: StrokeStyle(lineWidth: 1))
            lines(.short, 4).stroke(Theme.ink.opacity(0.3), style: StrokeStyle(lineWidth: 1))
            lines(.long, 8).stroke(Theme.ink.opacity(0.75), style: StrokeStyle(lineWidth: 1.4))
            ForEach(ticks.filter { $0.label != nil }) { t in
                Text(verbatim: t.label ?? "").font(Theme.fixed(13)).foregroundStyle(Theme.soft).fixedSize().position(x: Self.sharp(t.at, width), y: 19)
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

/// The range between 70 and 180, a quiet line at 70, and the two numbers beside the chart.
struct Limits: View {
    var high: CGFloat
    var low: CGFloat
    var width: CGFloat
    /// Room for the numbers.
    static let side: CGFloat = 30

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { $0.addRect(CGRect(x: 0, y: high, width: width, height: low - high)) }.fill(Theme.land.opacity(0.08))
            Path { $0.move(to: CGPoint(x: 0, y: low)); $0.addLine(to: CGPoint(x: width, y: low)) }.stroke(Theme.low.opacity(0.5), style: StrokeStyle(lineWidth: 1))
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
/// doses' own strip, so that a dose never covers a low.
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

/// The last hours and the next one: a dot for every reading, as on the Dexcom screen, and a few fainter ones for what comes next.
/// From each hour that the ruler numbers a thin line goes up to where the readings cross it. Drawn by hand, so that they meet exactly.
struct Profile: View {
    struct Ahead { var date: Date; var mid: Double }
    /// A meal, as far as the chart needs to know it.
    struct Plate: Equatable { var id: UUID; var date: Date; var name: String; var isFast = false }
    /// A dose or a meal on the strip under the readings.
    struct Flag: Identifiable { var id: UUID; var dose: Dose?; var plate: Plate?; var x: CGFloat; var y: CGFloat; var step: Int }

    var readings: [GlucoseReading]
    var ahead: [Ahead] = []
    /// What Claude expects at a few moments: rings, which the readings then hit or miss.
    var rings: [Ahead] = []
    var doses: [Dose] = []
    var plates: [Plate] = []
    /// The app lays buttons where the doses stand, and draws them itself.
    var drawsDoses = true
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
                next(plane)
                claude(plane)
                if drawsDoses { ForEach(flags) { f in Group { if let d = f.dose { DoseFlag(units: d.units, size: Self.flag) } else { MealFlag(size: Self.flag, isFast: f.plate?.isFast ?? false) } }.position(x: f.x, y: f.y) } }
                dots(plane)
                Ruler(ticks: ticks, width: plane.width).offset(y: plane.base)
                if let touched { reader(plane, touched) }
            }
        }
        // Time runs left to right, as on the Dexcom screen.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The strip of the doses grows by a step only when two flags would meet.
    func lay(_ size: CGSize) -> (Plane, [Flag]) {
        let highest: Int = readings.map(\.mgdl).max() ?? 0
        var p = Plane(width: max(1, size.width - Limits.side), base: max(1, size.height - Ruler.height), start: Self.start(now, span),
                      end: Self.end(now, isAhead: !ahead.isEmpty), top: Double(min(405, max(210, highest + 25))))
        let f = flags(p)
        p.height = max(1, p.base - 8 - Self.flag - CGFloat(f.map(\.step).max() ?? 0) * Self.rise)
        return (p, f)
    }

    /// From each numbered hour up to the readings.
    private func hours(_ p: Plane, _ ticks: [Tick]) -> some View {
        let length = p.end.timeIntervalSince(p.start)
        return Path { path in
            for t in ticks where t.size == .long {
                guard let v = readings.value(at: p.start.addingTimeInterval(t.at * length)) else { continue }
                let x = Ruler.sharp(t.at, p.width)
                path.move(to: CGPoint(x: x, y: p.base)); path.addLine(to: CGPoint(x: x, y: p.y(v)))
            }
        }
        .stroke(Theme.ink.opacity(0.16), style: StrokeStyle(lineWidth: 1))
    }

    /// The next hour, a dot every ten minutes.
    private func next(_ p: Plane) -> some View {
        Path { path in
            for a in ahead where p.x(a.date) < p.width - 2 {
                path.addEllipse(in: CGRect(x: p.x(a.date) - 1.7, y: p.y(a.mid) - 1.7, width: 3.4, height: 3.4))
            }
        }
        .fill(Theme.dose.opacity(0.55))
    }

    private func claude(_ p: Plane) -> some View {
        let shown = rings.filter { $0.date > p.start && p.x($0.date) < p.width - 4 }
        return ZStack(alignment: .topLeading) {
            Path { path in
                for r in shown { path.addEllipse(in: CGRect(x: p.x(r.date) - 5, y: p.y(r.mid) - 5, width: 10, height: 10)) }
            }
            .stroke(Theme.ink.opacity(0.85), style: StrokeStyle(lineWidth: 1.8))
            if let r = shown.last {
                Text(verbatim: "Claude \(Int(r.mid))").font(Theme.fixed(12, .bold)).foregroundStyle(Theme.ink).fixedSize()
                    .position(x: min(p.x(r.date), p.width - 34), y: max(8, p.y(r.mid) - 15))
            }
        }
    }

    // MARK: Doses

    static let flag: CGFloat = 20
    /// From one step to the next: room for a finger on each.
    private static let rise: CGFloat = 27

    /// Each dose where it was taken and each meal where it was eaten; one that would cover another stands a step higher.
    private func flags(_ p: Plane) -> [Flag] {
        var out: [Flag] = []
        func stand(_ id: UUID, _ date: Date, _ dose: Dose?, _ plate: Plate?) {
            guard date > p.start, date < p.end else { return }
            let x = min(max(p.x(date), Self.flag / 2), p.width - Self.flag / 2)
            var step = 0
            while step < 2, out.contains(where: { $0.step == step && abs(x - $0.x) < Self.flag + 2 }) { step += 1 }
            out.append(Flag(id: id, dose: dose, plate: plate, x: x, y: p.base - 6 - Self.flag / 2 - CGFloat(step) * Self.rise, step: step))
        }
        // Doses first: they keep the lowest places, and a meal stands above its dose.
        for d in doses.sorted(by: { $0.date < $1.date }) { stand(d.id, d.date, d, nil) }
        for m in plates.sorted(by: { $0.date < $1.date }) { stand(m.id, m.date, nil, m) }
        return out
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

struct MealFlag: View {
    var size: CGFloat = 20
    var isFast = false
    var body: some View {
        Image(systemName: isFast ? "bolt.fill" : "fork.knife").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(isFast ? Theme.high : Theme.ink)
            .frame(width: size + 2, height: size + 2)
            .background(Theme.card, in: Circle())
            .overlay { Circle().stroke(isFast ? Theme.high : Theme.ink.opacity(0.35)) }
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
