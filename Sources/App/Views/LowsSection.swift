import SwiftUI

/// The lows of the last month, for him to say which were only the sensor. Sorted ones step back; the statistics follow at once.
struct LowsSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var showsAll = false

    var body: some View {
        let open = model.lows.filter { $0.isPressed == nil }, likely = open.filter(\.looksPressed), shown = Array((open + model.lows.filter { $0.isPressed != nil }).prefix(showsAll ? 80 : 4))
        VStack(alignment: .leading, spacing: 12) {
            Title("هبوطاتك")
            if model.lows.isEmpty {
                Text("لا هبوط في آخر 30 يوماً.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            } else {
                share
                if likely.count > 1 {
                    Button { model.judge(likely, pressed: true) } label: { Text("\(Say.lows(likely.count, subject: true)) شكلها ضغط، علّمها كلها").font(Theme.sans(17, .bold)).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(Solid(color: Theme.dose))
                }
                ForEach(shown) { row($0) }
                if model.lows.count > 4 { Button(showsAll ? "أقل" : "كل الهبوطات (\(model.lows.count))") { withAnimation { showsAll.toggle() } }.font(Theme.sans(15, .bold)).foregroundStyle(Theme.dose).frame(minHeight: 44) }
                Text("ما تعلّمه ضغطاً يخرج من الإحصاءات فقط. التنبيهات تبقى كما هي، والتقرير يبقى مثل Clarity.").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Two numbers only once there is a difference to see.
    @ViewBuilder private var share: some View {
        if let s = model.report?.periods[14], model.lows.contains(where: { $0.isPressed == true }) {
            HStack(spacing: 26) {
                figure("تحت 70 في 14 يوماً", s.below, s.below >= Stats.lowGoal ? Theme.low : Theme.land)
                figure("مع الضغط على الحساس", model.rawBelow, Theme.soft)
            }
        }
    }

    private func figure(_ name: String, _ x: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: String(format: "%.1f%%", x * 100)).font(Theme.sans(22, .bold, relativeTo: .title3)).foregroundStyle(color)
            Text(name).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
        }
    }

    private func row(_ l: LowSpell) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                LowCurve(spell: l).frame(width: 76, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Say.line(Say.day(l.start) + "،", Say.clock(l.start))).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
                    Text("أقلها \(l.lowest)، \(Say.duration(minutes: l.minutes))" + (l.looksPressed && l.isPressed == nil ? "، شكله ضغط" : "")).font(Theme.sans(14)).foregroundStyle(Theme.soft)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                choice("ضغط على الحساس", l, true)
                choice("حقيقي", l, false)
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.7) }
    }

    /// Pressing the chosen one again takes the word back.
    private func choice(_ name: String, _ l: LowSpell, _ pressed: Bool) -> some View {
        let isOn = l.isPressed == pressed, color = pressed ? Theme.dose : Theme.low
        return Button { UISelectionFeedbackGenerator().selectionChanged(); model.judge([l], pressed: isOn ? nil : pressed) } label: {
            HStack(spacing: 6) {
                if isOn { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                Text(name).font(Theme.sans(16, .bold))
            }
            .foregroundStyle(isOn ? .white : color).frame(maxWidth: .infinity, minHeight: 44)
            .background(isOn ? color : color.opacity(0.1), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityLabel(Text(verbatim: name + "، " + Say.clock(l.start)))
    }
}

/// The readings around one low, with the line at 70.
struct LowCurve: View {
    var spell: LowSpell

    var body: some View {
        GeometryReader { g in
            let all = spell.around, first = all.first?.date ?? spell.start, length = max(1, (all.last?.date ?? spell.end).timeIntervalSince(first))
            let top = Double(max(110, (all.map(\.mgdl).max() ?? 110) + 5)), floor = 40.0
            let y: (Double) -> CGFloat = { g.size.height * CGFloat(1 - (min(max($0, floor), top) - floor) / (top - floor)) }
            ZStack(alignment: .topLeading) {
                Path { $0.move(to: CGPoint(x: 0, y: y(70))); $0.addLine(to: CGPoint(x: g.size.width, y: y(70))) }.stroke(Theme.low.opacity(0.5), style: StrokeStyle(lineWidth: 1))
                ForEach([false, true], id: \.self) { low in
                    Path { path in
                        for r in all where (r.mgdl < 70) == low {
                            let x = (g.size.width - 4) * CGFloat(r.date.timeIntervalSince(first) / length) + 2
                            path.addEllipse(in: CGRect(x: x - 1.7, y: y(Double(r.mgdl)) - 1.7, width: 3.4, height: 3.4))
                        }
                    }
                    .fill(low ? Theme.low : Theme.land)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// How far off Claude's forecasts were, beside the phone's own on the same moments.
struct ExpectedSection: View {
    @EnvironmentObject private var model: AppModel
    private static let fewest = 5

    var body: some View {
        if model.settings.cloud || !model.expected.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Title("توقعات Claude")
                if let most = model.misses.map(\.count).max(), most >= Self.fewest {
                    ForEach(model.misses.filter { $0.count >= Self.fewest }) { line($0) }
                    Text("متوسط الفرق عن القراءة التي جاءت فعلاً. الأقل أدق.").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
                } else {
                    Text("تظهر دقتها بعد \(Self.fewest) توقعات. عندك الآن \(model.expected.count).").font(Theme.sans(16)).foregroundStyle(Theme.soft)
                }
                ForEach(model.expected.suffix(3).reversed()) { e in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Say.line(Say.day(e.date) + "،", Say.clock(e.date) + "، كان \(e.start)")).font(Theme.sans(16, .bold)).foregroundStyle(Theme.ink)
                        ForEach(Expected.steps.filter { e.path[$0] != nil }, id: \.self) { m in
                            Text("بعد \(Say.duration(minutes: m)): توقع \(e.path[m] ?? 0)" + (came(e, m).map { "، وصار \($0)" } ?? "")).font(Theme.sans(15)).foregroundStyle(Theme.ink)
                        }
                        if !e.why.isEmpty { Text(e.why).font(Theme.sans(14)).foregroundStyle(Theme.soft) }
                    }
                    .fixedSize(horizontal: false, vertical: true).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.7) }
                }
            }
        }
    }

    private func line(_ m: Expected.Miss) -> some View {
        HStack(spacing: 10) {
            Text("بعد \(Say.duration(minutes: m.minutes))").foregroundStyle(Theme.ink)
            Spacer()
            Text("Claude \(Int(m.claude.rounded()))").font(Theme.sans(16, .bold)).foregroundStyle(m.phone.map { m.claude <= $0 } ?? true ? Theme.land : Theme.ink)
            if let p = m.phone { Text("التطبيق \(Int(p.rounded()))").font(Theme.sans(16, .bold)).foregroundStyle(p < m.claude ? Theme.land : Theme.ink) }
            Text("من \(m.count)").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
        }
        .font(Theme.sans(16)).padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.7) }
    }

    private func came(_ e: Expected, _ m: Int) -> Int? {
        let t = e.date.addingTimeInterval(Double(m) * 60)
        guard t < Date(), let r = try? model.database.readings(from: t.addingTimeInterval(-600), to: t.addingTimeInterval(600)) else { return nil }
        return r.value(at: t).map { Int($0.rounded()) }
    }
}
