import ActivityKit
import SwiftUI
import WidgetKit

struct LiveCardWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveCard.self) { context in
            LockCard(state: context.state, isOld: context.isStale)
                .arabic()
                .activityBackgroundTint(Theme.paper)
                .activitySystemActionForegroundColor(Theme.ink)
        } dynamicIsland: { context in
            let s = context.state, r = GlucoseReading(date: s.date, mgdl: s.mgdl, rate: s.rate)
            let number = context.isStale ? "---" : r.display
            // The island is black by design of the phone, so its ink is white.
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Text(number).font(Theme.number(40)).foregroundStyle(.white)
                        if !context.isStale { TrendArrow(trend: Trend(rate: s.rate), size: 20, color: .white) }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.isStale ? "قراءة قديمة" : Trend(rate: s.rate)?.label ?? "").font(Theme.fixed(14, .bold)).foregroundStyle(.white)
                        if let next = s.inHalfHour, !context.isStale { Text("بعد نصف ساعة \(next)").font(Theme.fixed(12)).foregroundStyle(.white.opacity(0.75)) }
                    }
                    .arabic()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let units = s.units, let a = s.doseStart, let b = s.doseEnd, b > a { DoseBar(units: units, start: a, end: b, ink: .white, soft: .white.opacity(0.75)).arabic() }
                }
            } compactLeading: {
                Text(number).font(Theme.fixed(16, .bold)).foregroundStyle(.white)
            } compactTrailing: {
                TrendArrow(trend: context.isStale ? nil : Trend(rate: s.rate), size: 14, color: .white)
            } minimal: {
                Text(number).font(Theme.fixed(13, .bold)).foregroundStyle(.white).minimumScaleFactor(0.7)
            }
        }
    }
}

struct LockCard: View {
    var state: LiveCard.ContentState
    var isOld: Bool

    var body: some View {
        let r = GlucoseReading(date: state.date, mgdl: state.mgdl, rate: state.rate)
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(isOld ? "---" : r.display).font(Theme.number(54)).foregroundStyle(isOld ? Theme.soft : Theme.ink).contentTransition(.numericText()).fixedSize()
                if !isOld { TrendArrow(trend: Trend(rate: state.rate), size: 24, color: Theme.tint(r.zone)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(isOld ? "لا قراءة حالية" : Trend(rate: state.rate)?.label ?? "بلا اتجاه بعد").font(Theme.fixed(16, .bold)).foregroundStyle(isOld ? Theme.low : Theme.ink)
                    Group {
                        if isOld { Text("آخر قراءة \(r.display) الساعة \(Say.clock(r.date))") }
                        else if state.lowAhead, let p = state.lowHour { Text("احتمال هبوط \(Say.percent(p))").foregroundStyle(Theme.low) }
                        else if let next = state.inHalfHour { Text("بعد نصف ساعة \(next)") }
                    }
                    .font(Theme.fixed(13, .medium)).foregroundStyle(Theme.soft)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                MiniProfile(history: points, from: state.date.addingTimeInterval(-2 * 3600), to: state.date, isLive: !isOld).frame(width: 78, height: 48)
            }
            if let units = state.units, let a = state.doseStart, let b = state.doseEnd, b > a {
                DoseBar(units: units, start: a, end: b, ink: Theme.ink, soft: Theme.soft)
            } else {
                Link(destination: SharedBox.dialURL) {
                    Label("سجّل جرعة", systemImage: "syringe").font(Theme.fixed(15, .bold)).foregroundStyle(Theme.dose).frame(maxWidth: .infinity, minHeight: 38)
                        .background(Theme.dose.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(16)
        .environment(\.forcedLook, .paper) // the card always keeps its own paper
    }

    private var points: [Snapshot.Point] {
        state.history.enumerated().map { .init(t: state.date.addingTimeInterval(Double($0.offset - state.history.count + 1) * 300), v: $0.element) }
    }
}

/// The dose's three hours, moving by themselves even while the app sleeps.
struct DoseBar: View {
    var units: Int
    var start: Date
    var end: Date
    var ink: Color
    var soft: Color

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text("جرعة \(Say.units(units))").foregroundStyle(ink)
                Spacer()
                Text("تنتهي \(Say.clock(end))").foregroundStyle(soft)
                Text(timerInterval: start...end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 62, alignment: .trailing).foregroundStyle(ink)
            }
            .font(Theme.fixed(13, .bold))
            .lineLimit(1)
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(Theme.dose)
        }
    }
}
