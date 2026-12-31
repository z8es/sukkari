import SwiftUI

/// Units and injections: the last seven days side by side, and the averages over four stretches of time.
struct DoseTrends: View {
    var tally: DoseTally

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Title("وحداتك وإبرك")
            if tally.days.isEmpty {
                Text("تظهر بعد أول يوم كامل من الجرعات.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            } else {
                Week(tally: tally)
                averages(tally)
            }
        }
    }

    private func averages(_ t: DoseTally) -> some View {
        let spans = Span.allCases.filter { $0 != .today }
        return VStack(alignment: .leading, spacing: 8) {
            Text("متوسطك في اليوم").font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.ink)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 9) {
                GridRow {
                    Text(" ")
                    ForEach(spans) { Text("آخر \($0.label)").frame(maxWidth: .infinity, alignment: .leading) }
                }
                .font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft)
                line("وحدات", spans.map { t.average($0)?.units })
                line("إبر", spans.map { t.average($0)?.shots })
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            if let q = t.average(.quarter) {
                Text("من \(Say.days(q.days)) سجّلت فيها جرعات، واليوم غير محسوب لأنه لم ينتهِ.").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func line(_ name: String, _ values: [Double?]) -> some View {
        GridRow {
            Text(name).font(Theme.sans(15)).foregroundStyle(Theme.ink)
            ForEach(values.indices, id: \.self) { i in
                Text(values[i].map(Say.decimal) ?? "-").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Seven columns: the units of each day as height, the injections under the day's name.
    private struct Week: View {
        var tally: DoseTally

        var body: some View {
            let calendar = Calendar.current
            let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: tally.today.date) }.map { d in
                d == tally.today.date ? tally.today : tally.days.first { $0.date == d } ?? .init(date: d)
            }
            let top = Double(max(10, days.map(\.units).max() ?? 0))
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days) { d in
                    let isToday = d.date == tally.today.date
                    VStack(spacing: 3) {
                        Text(d.shots == 0 ? " " : "\(d.units)").font(Theme.sans(14, .bold, relativeTo: .footnote)).foregroundStyle(Theme.ink)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(d.shots == 0 ? Theme.line : isToday ? Theme.dose : Theme.dose.opacity(0.45))
                            .frame(height: max(3, 56 * Double(d.units) / top))
                        Text(isToday ? "اليوم" : Say.weekday(d.date)).font(Theme.sans(11, isToday ? .bold : .regular, relativeTo: .caption2)).foregroundStyle(Theme.ink)
                        Text(d.shots == 0 ? "لا شيء" : Say.shots(d.shots, subject: true)).font(Theme.sans(11, relativeTo: .caption2)).foregroundStyle(Theme.soft)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Say.day(d.date)): \(Say.units(d.units, subject: true)) في \(Say.shots(d.shots))")
                }
            }
        }
    }
}
