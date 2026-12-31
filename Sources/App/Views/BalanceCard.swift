import SwiftUI

extension Mark {
    var color: Color { self == .good ? Theme.land : self == .close ? Theme.high : Theme.low }
}

/// Time in range and swing for today, 7, 14, 30 and 90 days, each against its goal. Touch a row to read it in full.
struct BalanceCard: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("balanceSpan") private var chosen = Span.today.rawValue

    var body: some View {
        let span = Span(rawValue: chosen) ?? .today, s = model.balance[span] ?? Stats([])
        VStack(alignment: .leading, spacing: 14) {
            Title("نطاقك وتذبذبك")
            if s.isEnough { figures(s) } else {
                Text(span == .today ? "تظهر أرقام اليوم بعد ساعة من القراءات." : "لا توجد قراءات في هذه المدة بعد.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("المدة").frame(width: 58, alignment: .leading)
                    Spacer(minLength: 0)
                    Text("في النطاق").frame(width: 58, alignment: .trailing)
                    Text("التذبذب").frame(width: 58, alignment: .trailing)
                }
                .font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft).padding(.horizontal, 8)
                ForEach(Span.allCases) { row($0, isChosen: $0 == span) }
            }
            if let note = Self.note(span, s) { Text(note).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true) }
        }
        .card()
    }

    /// Averages over a stretch with many days missing say so.
    static func note(_ span: Span, _ s: Stats) -> String? {
        guard span != .today, s.isEnough, s.days < Double(span.rawValue) * 0.9 else { return nil }
        return "من \(Say.days(max(1, Int(s.days.rounded())))) فيها قراءات خلال هذه المدة."
    }

    private func figures(_ s: Stats) -> some View {
        HStack(alignment: .top, spacing: 8) {
            figure("منخفض", Stats.percent(s.below), "أقل من 4%", Theme.low, flag: s.lowMark == .off ? Theme.low : nil)
            figure("في النطاق", Stats.percent(s.inRange), "70% أو أكثر", Theme.land, flag: s.rangeMark == .good ? nil : s.rangeMark.color)
            figure("مرتفع", Stats.percent(s.above), "أقل من 25%", Theme.high, flag: s.highMark == .good ? nil : s.highMark.color)
            figure("التذبذب", Stats.percent(s.cv), "36% أو أقل", s.swingMark.color, flag: s.swingMark.color, word: s.swingWord)
        }
    }

    private func figure(_ name: String, _ value: String, _ goal: String, _ color: Color, flag: Color?, word: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(name).font(Theme.sans(13, .medium, relativeTo: .caption)).foregroundStyle(Theme.ink)
            }
            Text(value).font(Theme.number(30)).foregroundStyle(flag ?? Theme.ink)
            if let word { Text(word).font(Theme.sans(12, .bold, relativeTo: .caption2)).foregroundStyle(color) }
            Text(Say.line("الهدف", goal)).font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
        .lineLimit(word == nil ? 2 : 1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ span: Span, isChosen: Bool) -> some View {
        let s = model.balance[span] ?? Stats([])
        return Button { withAnimation(.snappy(duration: 0.2)) { chosen = span.rawValue } } label: {
            HStack(spacing: 10) {
                Text(span.label).font(Theme.sans(15, isChosen ? .bold : .regular)).foregroundStyle(Theme.ink).frame(width: 58, alignment: .leading)
                if s.isEnough {
                    RangeBar(stats: s).frame(height: 14)
                    Text(Stats.percent(s.inRange)).font(Theme.sans(16, .bold)).foregroundStyle(s.rangeMark == .good ? Theme.ink : s.rangeMark.color).frame(width: 46, alignment: .trailing)
                    HStack(spacing: 5) {
                        Text(Stats.percent(s.cv)).font(Theme.sans(16, .bold)).foregroundStyle(Theme.ink)
                        Circle().fill(s.swingMark.color).frame(width: 10, height: 10)
                    }
                    .frame(width: 58, alignment: .trailing)
                } else {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background(isChosen ? Theme.land.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(s.isEnough ? "\(span.label): \(Stats.percent(s.inRange)) في النطاق، والتذبذب \(Stats.percent(s.cv))، \(s.swingWord)" : "\(span.label): لا قراءات كافية")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension View {
    /// The box that groups one subject on the first screen.
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line))
    }
}
