import SwiftUI

/// The app's profile chart, drawn small and light enough for a widget.
struct MiniProfile: View {
    @Environment(\.look) private var look
    var history: [Snapshot.Point]
    var ahead: [Snapshot.Ahead] = []
    var doses: [Dose] = []
    var from: Date
    var to: Date
    var showsBand = true
    /// False when the last reading is old: the line stays, its live dot does not.
    var isLive = true

    var body: some View {
        GeometryReader { g in
            let highest: Int = max(200, (history.map(\.v).max() ?? 0) + 15), span: TimeInterval = max(1, to.timeIntervalSince(from))
            let y = Rise(low: 40, high: Double(highest), bottom: g.size.height).y
            let x = { (t: Date) -> CGFloat in g.size.width * CGFloat(t.timeIntervalSince(from) / span) }
            let points = history.filter { $0.t >= from }
            ZStack(alignment: .topLeading) {
                if showsBand {
                    Rectangle().fill(look.land.opacity(0.1)).frame(height: y(70) - y(180)).offset(y: y(180))
                }
                LowLine(y: y(70), width: g.size.width)

                if let last = points.last, !ahead.isEmpty {
                    Path { p in
                        p.move(to: CGPoint(x: x(last.t), y: y(last.v)))
                        for a in ahead { p.addLine(to: CGPoint(x: x(a.t), y: y(a.high))) }
                        for a in ahead.reversed() { p.addLine(to: CGPoint(x: x(a.t), y: y(a.low))) }
                        p.closeSubpath()
                    }
                    .fill(look.dose.opacity(0.18))
                    Path { p in
                        p.move(to: CGPoint(x: x(last.t), y: y(last.v)))
                        for a in ahead { p.addLine(to: CGPoint(x: x(a.t), y: y(a.mid))) }
                    }
                    .stroke(look.dose, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [1.5, 4]))
                }

                line(points, x: x, y: y).stroke(look.ink, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                ForEach(doses.filter { $0.date >= from && $0.date <= to }) { d in
                    DoseChip(units: d.units).position(x: min(max(x(d.date), 9), g.size.width - 9), y: g.size.height - 8)
                }

                if let last = points.last {
                    Circle().fill(look.tint(isLive ? Zone(last.v) : nil)).frame(width: 8, height: 8).position(x: x(last.t), y: y(last.v))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    /// A gap in the readings stays a gap in the line.
    private func line(_ points: [Snapshot.Point], x: (Date) -> CGFloat, y: (Int) -> CGFloat) -> Path {
        var p = Path(), last: Date?
        for q in points {
            let at = CGPoint(x: x(q.t), y: y(q.v))
            if let last, q.t.timeIntervalSince(last) < 16 * 60 { p.addLine(to: at) } else { p.move(to: at) }
            last = q.t
        }
        return p
    }
}

/// The line at 70, the same in every drawing.
struct LowLine: View {
    @Environment(\.look) private var look
    var y: CGFloat
    var width: CGFloat

    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: width, y: y))
        }
        .stroke(look.low.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }
}

/// A dose on a time axis.
struct DoseChip: View {
    @Environment(\.look) private var look
    var units: Int

    var body: some View {
        Text("\(units)")
            .font(Theme.fixed(11, .bold))
            .foregroundStyle(look.onButton)
            .frame(minWidth: 17, minHeight: 16)
            .background(look.button, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
