import SwiftUI

/// An arc measured in turns, from the top and clockwise.
func arc(_ center: CGPoint, _ radius: CGFloat, from: Double, to: Double) -> Path {
    Path { p in
        p.addArc(center: center, radius: radius, startAngle: .degrees(from * 360 - 90), endAngle: .degrees(to * 360 - 90), clockwise: false)
    }
}

func point(_ center: CGPoint, _ radius: CGFloat, at turn: Double) -> CGPoint {
    let a = turn * 2 * Double.pi, r = Double(radius)
    let dx = r * sin(a), dy = r * cos(a)
    return CGPoint(x: Double(center.x) + dx, y: Double(center.y) - dy)
}

/// Glucose to points, top down. Values past either end stay on it.
struct Rise {
    var low: Double
    var high: Double
    var top: CGFloat = 0
    var bottom: CGFloat

    func y(_ v: Int) -> CGFloat {
        let held: Double = min(max(Double(v), low), high)
        let share: Double = (high - held) / (high - low)
        return top + (bottom - top) * CGFloat(share)
    }
}

/// How far through its day a moment is, 0 to 1.
func share(ofDay t: Date) -> Double {
    let c = Calendar.current.dateComponents([.hour, .minute], from: t)
    let minutes: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
    return Double(minutes) / 1440
}

/// Today as a ring of twenty-four hours: midnight on top, noon below, a hand at this moment and the doses on the track.
struct DayRing: View {
    @Environment(\.look) private var look
    var strip: DayStrip?
    var doses: [Dose] = []
    var now: Date
    var width: CGFloat = 13
    var namesHours = true

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height), radius = (side - width) / 2
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2), hand = share(ofDay: now)
            ZStack {
                arc(c, radius, from: 0, to: 1).stroke(look.track, lineWidth: width)
                zone(.inRange, c, radius)
                zone(.high, c, radius)
                zone(.low, c, radius)
                ForEach(doses) { d in
                    Circle().fill(look.dose).overlay { Circle().stroke(look.halo, lineWidth: 1.6) }.frame(width: 9, height: 9).position(point(c, radius, at: share(ofDay: d.date)))
                }
                needle(c, radius, hand).stroke(look.halo, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                needle(c, radius, hand).stroke(look.ink, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                if namesHours {
                    Text(Say.clock(minute: 0)).position(x: c.x, y: c.y - radius + width / 2 + 10)
                    Text(Say.clock(minute: 720)).position(x: c.x, y: c.y + radius - width / 2 - 10)
                }
            }
            .font(Theme.fixed(9))
            .foregroundStyle(look.soft)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func zone(_ zone: Zone, _ c: CGPoint, _ radius: CGFloat) -> some View {
        var p = Path()
        for s in strip?.stretches ?? [] where s.zone == zone { 
            // Lifts the pen first: an arc added after another is otherwise joined to it by a straight line across the ring.
            let from = Double(s.from) / 96, to = Double(s.to) / 96
            p.move(to: point(c, radius, at: from))
            p.addArc(center: c, radius: radius, startAngle: .degrees(from * 360 - 90), endAngle: .degrees(to * 360 - 90), clockwise: false)
        }
        return p.stroke(look.area(zone), lineWidth: width)
    }

    private func needle(_ c: CGPoint, _ radius: CGFloat, _ turn: Double) -> Path {
        Path { p in
            p.move(to: point(c, radius - width / 2 - 1.5, at: turn))
            p.addLine(to: point(c, radius + width / 2 - 0.5, at: turn))
        }
    }
}

/// One day as a bar, midnight to midnight.
struct DayBar: View {
    @Environment(\.look) private var look
    var strip: DayStrip
    /// Where the day has reached, 0 to 1; nil for a finished day.
    var hand: Double?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Rectangle().fill(look.track)
                zone(.inRange, g.size)
                zone(.high, g.size)
                zone(.low, g.size)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
            if let hand {
                Capsule().fill(look.ink).frame(width: 1.8, height: g.size.height + 4).position(x: g.size.width * CGFloat(hand), y: g.size.height / 2)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func zone(_ zone: Zone, _ size: CGSize) -> some View {
        let cell = size.width / CGFloat(DayStrip.quarters)
        var p = Path()
        for s in strip.stretches where s.zone == zone { p.addRect(CGRect(x: CGFloat(s.from) * cell, y: 0, width: CGFloat(s.to - s.from) * cell, height: size.height)) }
        return p.fill(look.area(zone))
    }
}

/// Days under each other on one clock, so that an hour that keeps going low shows as a column.
struct WeekMap: View {
    @Environment(\.look) private var look
    var days: [DayStrip]
    var now: Date

    var body: some View {
        VStack(spacing: 0) {
            ForEach(days, id: \.start) { d in row(d) }
            HStack(spacing: 6) {
                Color.clear.frame(width: 44, height: 12)
                AxisNames.day
                Color.clear.frame(width: 33, height: 12)
            }
        }
    }

    private func row(_ d: DayStrip) -> some View {
        let isToday = Calendar.current.isDate(d.start, inSameDayAs: now)
        return HStack(spacing: 6) {
            Text(Say.weekday(d.start, now: now)).foregroundStyle(isToday ? look.ink : look.soft).frame(width: 44, alignment: .leading)
            DayBar(strip: d, hand: isToday ? now.timeIntervalSince(d.start) / 86400 : nil).padding(.vertical, 2.5)
            Text("\(d.inRange)%").foregroundStyle(d.hasLow ? look.low : look.ink).frame(width: 33, alignment: .trailing)
        }
        .font(Theme.fixed(11, isToday ? .bold : .medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Say.weekday(d.start, now: now))، \(d.inRange)% في النطاق، \(d.lows == 0 ? "بلا هبوط" : Say.lows(d.lows, subject: true))")
    }
}

/// Names set exactly under their place on an axis. The two at its ends stay inside it.
struct AxisNames: View {
    struct Name { var at: Double; var text: String }

    @Environment(\.look) private var look
    var names: [Name]

    /// Midnight, six, noon, six and midnight.
    static let day = AxisNames(names: [0, 360, 720, 1080, 1440].map { Name(at: Double($0) / 1440, text: Say.clock(minute: $0)) })

    var body: some View {
        GeometryReader { g in
            ForEach(names.indices, id: \.self) { i in
                let n = names[i], isFirst = n.at < 0.04, isLast = n.at > 0.96
                Text(n.text).fixedSize()
                    .frame(width: 60, alignment: isFirst ? .leading : isLast ? .trailing : .center)
                    .position(x: isFirst ? 30 : isLast ? g.size.width - 30 : g.size.width * CGFloat(n.at), y: 6)
            }
        }
        .font(Theme.fixed(10))
        .foregroundStyle(look.soft)
        .frame(height: 12)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// Now, half an hour and an hour ahead, with the range the forecast allows.
struct Fan: View {
    @Environment(\.look) private var look
    var snapshot: Snapshot
    var size: CGFloat = 20

    var body: some View {
        GeometryReader { g in
            let start: Int = snapshot.mgdl ?? 0, a = snapshot.ahead
            let highest: Int = max(start, 70, a.map(\.high).max() ?? 0), lowest: Int = min(start, 70, a.map(\.low).min() ?? 999)
            let dips = start < 70 || (a.count >= 12 && min(a[5].mid, a[11].mid) < 70)
            let rise = Rise(low: Double(lowest) - 4, high: Double(highest) + 4, top: size + 8, bottom: g.size.height - (dips ? size * 0.85 : 0))
            let room: CGFloat = g.size.width - 32
            let x = { (minutes: Int) -> CGFloat in 16 + room * CGFloat(minutes) / 60 }
            let y = rise.y
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: x(0), y: y(start)))
                    for (i, q) in a.enumerated() { p.addLine(to: CGPoint(x: x(i * 5 + 5), y: y(q.high))) }
                    for (i, q) in a.enumerated().reversed() { p.addLine(to: CGPoint(x: x(i * 5 + 5), y: y(q.low))) }
                    p.closeSubpath()
                }
                .fill(look.dose.opacity(0.17))
                LowLine(y: y(70), width: g.size.width)
                Path { p in
                    p.move(to: CGPoint(x: x(0), y: y(start)))
                    for (i, q) in a.enumerated() { p.addLine(to: CGPoint(x: x(i * 5 + 5), y: y(q.mid))) }
                }
                .stroke(look.dose, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1.5, 4.5]))
                stop(start, at: CGPoint(x: x(0), y: y(start)), size: size, dot: 10)
                if a.count >= 12 {
                    stop(a[5].mid, at: CGPoint(x: x(30), y: y(a[5].mid)), size: size * 0.86, dot: 8)
                    stop(a[11].mid, at: CGPoint(x: x(60), y: y(a[11].mid)), size: size * 0.86, dot: 8)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    /// A number under 70 stands below its mark, clear of the line at 70.
    private func stop(_ v: Int, at p: CGPoint, size: CGFloat, dot: CGFloat) -> some View {
        let isUnder = v < 70
        return ZStack {
            Circle().fill(look.tint(Zone(v))).overlay { Circle().stroke(look.halo, lineWidth: 1.5) }.frame(width: dot, height: dot).position(p)
            Text(GlucoseReading.display(v)).font(Theme.number(size)).foregroundStyle(look.ink).fixedSize().position(x: p.x, y: isUnder ? p.y + dot / 2 + size * 0.6 : p.y - dot / 2 - size * 0.55)
        }
    }
}

/// The names under a `Fan`.
struct FanNames: View {
    @Environment(\.look) private var look
    var names: [String]

    var body: some View {
        HStack(spacing: 0) {
            Text(names[0]).frame(width: 32)
            Spacer(minLength: 0)
            Text(names[1])
            Spacer(minLength: 0)
            Text(names[2]).frame(width: 32)
        }
        .font(Theme.fixed(10))
        .foregroundStyle(look.soft)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// A line of quarter-hour means, with its lowest point marked.
struct NightLine: View {
    @Environment(\.look) private var look
    var values: [Int]
    /// Quarters in the whole night, so that a running night fills from the left.
    var whole: Int

    var body: some View {
        GeometryReader { g in
            let highest: Int = max(180, values.max() ?? 0), step: CGFloat = g.size.width / CGFloat(max(whole, 1))
            let y = Rise(low: 38, high: Double(highest) + 8, bottom: g.size.height).y
            let x = { (i: Int) -> CGFloat in step * (CGFloat(i) + 0.5) }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(look.land.opacity(0.1)).frame(height: y(70) - y(180)).offset(y: y(180))
                LowLine(y: y(70), width: g.size.width)
                track(values, x: x, y: y).stroke(look.ink, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                if let i = values.indices.filter({ values[$0] > 0 }).min(by: { values[$0] < values[$1] }) {
                    Circle().fill(look.tint(Zone(values[i]))).frame(width: 8, height: 8).position(x: x(i), y: y(values[i]))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// Joins quarter-hour means; a zero is a gap.
func track(_ values: [Int], x: (Int) -> CGFloat, y: (Int) -> CGFloat) -> Path {
    var p = Path(), broken = true
    for (i, v) in values.enumerated() {
        guard v > 0 else { broken = true; continue }
        let at = CGPoint(x: x(i), y: y(v))
        if broken { p.move(to: at) } else { p.addLine(to: at) }
        broken = false
    }
    return p
}

/// Each night's lowest reading, let down like a sounding line towards 70.
struct Soundings: View {
    @Environment(\.look) private var look
    var nights: [Almanac.Night]

    var body: some View {
        GeometryReader { g in
            let step: CGFloat = g.size.width / CGFloat(max(nights.count, 1))
            let rise = Rise(low: 40, high: 140, top: 8, bottom: g.size.height - 20)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(look.line).frame(height: 1)
                LowLine(y: rise.y(70), width: g.size.width)
                ForEach(nights.indices, id: \.self) { i in
                    drop(nights[i].lowest, x: step * (CGFloat(i) + 0.5), y: rise.y(nights[i].lowest))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("أقل قراءة كل ليلة: " + nights.map { "\($0.lowest)" }.joined(separator: "، "))
    }

    private func drop(_ lowest: Int, x: CGFloat, y: CGFloat) -> some View {
        let isLow = lowest < 70, color = isLow ? look.low : look.land
        return ZStack {
            Path { p in
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: y))
            }
            .stroke(color.opacity(isLow ? 1 : 0.5), lineWidth: 2)
            Circle().fill(color).frame(width: 9, height: 9).position(x: x, y: y)
            Text(GlucoseReading.display(lowest)).font(Theme.fixed(11, isLow ? .bold : .medium)).foregroundStyle(isLow ? look.low : look.ink).fixedSize()
                .padding(.horizontal, 1).background(look.halo).position(x: x, y: y + 13)
        }
    }
}

/// Today's line over the middle half of the last thirty days.
struct TypicalChart: View {
    @Environment(\.look) private var look
    var bands: [Almanac.Band]
    var line: [Int]
    var doses: [Dose] = []

    var body: some View {
        GeometryReader { g in
            let highest: Int = max(180, line.max() ?? 0, bands.map(\.high).max() ?? 0), width: CGFloat = g.size.width
            let y = Rise(low: 40, high: Double(highest) + 6, bottom: g.size.height).y
            let x = { (minute: Double) -> CGFloat in width * CGFloat(minute / 1440) }
            ZStack(alignment: .topLeading) {
                area(x: x, y: y)
                    .fill(look.land.opacity(0.18))
                middle(x: x, y: y).stroke(look.land.opacity(look.oneTone ? 0.5 : 0.85), lineWidth: 1.6)
                LowLine(y: y(70), width: g.size.width)
                track(line, x: { x(Double($0) * 15 + 7.5) }, y: y).stroke(look.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                ForEach(doses) { d in
                    DoseChip(units: d.units).position(x: min(max(width * CGFloat(share(ofDay: d.date)), 9), width - 9), y: g.size.height - 8)
                }
                if let last = line.last, last > 0 {
                    Circle().fill(look.tint(Zone(last))).overlay { Circle().stroke(look.halo, lineWidth: 1.5) }.frame(width: 9, height: 9)
                        .position(x: x(Double(line.count - 1) * 15 + 7.5), y: y(last))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func area(x: (Double) -> CGFloat, y: (Int) -> CGFloat) -> Path {
        var p = middle(x: x, y: y, value: \.high)
        for b in bands.reversed() { p.addLine(to: CGPoint(x: x(Double(b.minute) + 15), y: y(b.low))) }
        p.closeSubpath()
        return p
    }

    private func middle(x: (Double) -> CGFloat, y: (Int) -> CGFloat, value: KeyPath<Almanac.Band, Int> = \.mid) -> Path {
        var p = Path()
        for (i, b) in bands.enumerated() {
            let at = CGPoint(x: x(Double(b.minute) + 15), y: y(b[keyPath: value]))
            if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
        }
        return p
    }
}

/// The estimate read off a map's scale bar, five to nine percent.
struct ScaleBar: View {
    @Environment(\.look) private var look
    var value: Double

    var body: some View {
        GeometryReader { g in
            let x = { (v: Double) -> CGFloat in g.size.width * CGFloat((min(max(v, 5), 9) - 5) / 4) }
            ZStack(alignment: .topLeading) {
                Path { p in for i in stride(from: 0, to: 8, by: 2) { p.addRect(CGRect(x: x(5 + Double(i) / 2), y: 12, width: g.size.width / 8, height: 7)) } }.fill(look.ink)
                Rectangle().stroke(look.ink, lineWidth: 1).frame(width: g.size.width, height: 7).offset(y: 12)
                Path { p in
                    p.move(to: CGPoint(x: x(value), y: 10))
                    p.addLine(to: CGPoint(x: x(value) - 5.5, y: 1))
                    p.addLine(to: CGPoint(x: x(value) + 5.5, y: 1))
                    p.closeSubpath()
                }
                .fill(value < 7 ? look.land : look.high)
                ForEach(5..<10, id: \.self) { n in
                    Text("\(n)").font(Theme.fixed(10)).foregroundStyle(look.soft).position(x: min(max(x(Double(n)), 3), g.size.width - 3), y: 27)
                }
            }
        }
        .frame(height: 34)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// The mean of each week, oldest on the left, with its first and last named.
struct WeeksLine: View {
    @Environment(\.look) private var look
    var weeks: [Int]

    var body: some View {
        GeometryReader { g in
            let known: [Int] = weeks.indices.filter { weeks[$0] > 0 }, v: [Int] = known.map { weeks[$0] }
            let y = Rise(low: Double(v.min() ?? 0) - 14, high: Double(v.max() ?? 1) + 12, bottom: g.size.height).y
            let step: CGFloat = (g.size.width - 24) / CGFloat(max(weeks.count - 1, 1))
            let x = { (i: Int) -> CGFloat in 12 + step * CGFloat(i) }
            ZStack(alignment: .topLeading) {
                track(weeks, x: x, y: y).stroke(look.land, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                if let last = known.last {
                    let dips = known.count > 1 && weeks[known[known.count - 2]] > weeks[last]
                    Circle().fill(look.land).frame(width: 9, height: 9).position(x: x(last), y: y(weeks[last]))
                    Text("\(weeks[last])").font(Theme.fixed(14, .bold)).foregroundStyle(look.ink).fixedSize().position(x: x(last), y: y(weeks[last]) + (dips ? 14 : -14))
                }
                if let first = known.first, first != known.last {
                    Text("\(weeks[first])").font(Theme.fixed(12, .medium)).foregroundStyle(look.soft).fixedSize().position(x: x(first), y: y(weeks[first]) - 13)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// A dose's three hours: what is left of them, open at the foot.
struct DoseArc: View {
    @Environment(\.look) private var look
    /// How much has passed, 0 to 1.
    var passed: Double
    var width: CGFloat = 11
    /// Half the opening at the foot, in turns. Without one the ring is whole and runs from the top, like a timer's.
    var gap = 0.11
    /// The bead at the present moment. The small ring does without it.
    var hasBead = true

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height), radius = (side - width - (hasBead ? 5 : 0)) / 2, c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let start: Double = gap > 0 ? gap - 0.5 : 0, end: Double = gap > 0 ? 0.5 - gap : 1, now: Double = start + (end - start) * min(max(passed, 0), 1)
            ZStack {
                arc(c, radius, from: start, to: end).stroke(look.track, style: StrokeStyle(lineWidth: width, lineCap: .round))
                arc(c, radius, from: now, to: end).stroke(look.dose, style: StrokeStyle(lineWidth: width, lineCap: .round))
                if hasBead { Circle().fill(look.oneTone ? look.dose : look.halo).overlay { Circle().stroke(look.dose, lineWidth: 3) }.frame(width: width + 5, height: width + 5).position(point(c, radius, at: now)) }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// The sensor's days as a ring, one piece each; the days gone are faint.
struct SensorRing: View {
    @Environment(\.look) private var look
    var days: Int
    var gone: Double
    var width: CGFloat = 11

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height), radius = (side - width) / 2, c = CGPoint(x: g.size.width / 2, y: g.size.height / 2), space = 0.008
            ZStack {
                ForEach(0..<max(days, 1), id: \.self) { i in
                    let whole = Double(max(days, 1)), from: Double = Double(i) / whole + space, to: Double = Double(i + 1) / whole - space
                    let part: Double = min(1, max(0, gone - Double(i)))
                    arc(c, radius, from: from, to: to).stroke(look.track, lineWidth: width)
                    if part < 1 { arc(c, radius, from: from + (to - from) * part, to: to).stroke(look.land.opacity(0.8), lineWidth: width) }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}
