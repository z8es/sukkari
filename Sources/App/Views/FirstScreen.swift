import SwiftUI

// The pieces of the first screen. They know nothing of the app, so they can be drawn and looked at anywhere.

/// The number and where it is going: what the app is opened for. One line under it says the rest, and takes a colour only to warn.
struct Hero: View {
    var value: String
    var trend: Trend?
    var zone: Zone?
    var line: String
    var lineColor = Theme.ink
    var detail: String?
    var size: CGFloat = 116

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 14) {
                Text(verbatim: value)
                    .font(Theme.number(size))
                    .foregroundStyle(zone == nil ? Theme.soft : Theme.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText(value: Double(value) ?? 0))
                if trend != nil { TrendArrow(trend: trend, size: 38, color: Theme.tint(zone)) }
            }
            .frame(height: size * 0.88)
            Text(verbatim: line).font(Theme.sans(18, .medium, relativeTo: .headline)).foregroundStyle(lineColor).lineLimit(1).minimumScaleFactor(0.8)
            if let detail {
                Text(verbatim: detail).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 3, 6, 12 or 24 hours of the chart. Only the chosen one spells itself out.
struct HourTabs: View {
    var chosen: ChartHours
    var choose: (ChartHours) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ChartHours.allCases) { h in
                let isOn = h == chosen
                Button { choose(h) } label: {
                    Text(verbatim: isOn ? h.label : "\(h.rawValue)")
                        .font(Theme.sans(15, isOn ? .bold : .regular, relativeTo: .subheadline))
                        .foregroundStyle(isOn ? Theme.ink : Theme.soft)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 14)
                        .frame(minWidth: 48, minHeight: 30)
                        .background(isOn ? Theme.line.opacity(0.75) : Color.clear, in: Capsule())
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("آخر \(h.label)")
            }
        }
    }
}

/// Now, or one, two or three minutes ago.
struct MinuteChips: View {
    var chosen: Int
    var choose: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach([0, 1, 2, 3], id: \.self) { m in
                let isOn = m == chosen
                Button { choose(m) } label: {
                    Text(verbatim: m == 0 ? "الآن" : "قبل \(m) د")
                        .font(Theme.sans(15, isOn ? .bold : .regular, relativeTo: .subheadline))
                        .foregroundStyle(isOn ? Theme.dose : Theme.soft)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Theme.dose.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The swing over five stretches of time: a colour, a number and a name each, and the goal said once.
struct Swing: View {
    struct Item: Identifiable { var id: Int; var name: String; var value: String; var color: Color; var word = "" }
    var items: [Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Heading(title: "التذبذب", note: "الهدف 36% أو أقل")
            HStack(spacing: 0) {
                ForEach(items) { i in
                    VStack(spacing: 6) {
                        Circle().fill(i.color).frame(width: 10, height: 10)
                        Text(verbatim: i.value).font(Theme.sans(20, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                        Text(verbatim: i.name).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(i.name): \(i.value) \(i.word)")
                }
            }
        }
    }
}

/// A card's name, and at the other end the one thing worth saying beside it.
struct Heading: View {
    var title: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: title).font(Theme.sans(20, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            if let note { Text(verbatim: note).font(Theme.sans(14, relativeTo: .subheadline)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.8) }
        }
    }
}

/// One dose of today: the units, the clock, and how long it still works.
struct DoseLine: View {
    var units: Int
    var time: String
    var left: String?

    var body: some View {
        HStack(spacing: 14) {
            DoseFlag(units: units, size: 28)
            Text(verbatim: time).font(Theme.sans(17, .medium)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            if let left { Text(verbatim: left).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.dose) }
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.soft)
        }
        .frame(height: 48)
        .contentShape(Rectangle())
    }
}
