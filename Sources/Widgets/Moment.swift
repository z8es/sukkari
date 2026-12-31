import AppIntents
import SwiftUI
import WidgetKit

/// One state of a widget. The same snapshot gives several: live now, ageing in eleven minutes, dose over later.
struct Moment: TimelineEntry {
    var date: Date
    var snapshot: Snapshot
    var almanac: Almanac
    var units: Int
    /// A dose saved in the last five minutes, which the widget can still take back.
    var saved: Dose?

    /// iOS refreshes a widget when it chooses, so a reading here can be older than the app's. Its time then comes
    /// forward and its arrow goes, and after half an hour the number goes too.
    enum Age { case live, ageing, gone }

    var age: Age {
        guard snapshot.mgdl != nil, let d = snapshot.date else { return .gone }
        if ReadingLog.isLive(d, now: date) { return .live }
        return date.timeIntervalSince(d) < ReadingLog.goneAfter ? .ageing : .gone
    }

    var isLive: Bool { age == .live }
    var reading: GlucoseReading? { snapshot.date.flatMap { d in snapshot.mgdl.map { GlucoseReading(date: d, mgdl: $0, rate: snapshot.rate) } } }
    var hour: Int { Calendar.current.component(.hour, from: date) }
    /// Whether today's drawings are really of today.
    var today: DayStrip? { snapshot.today.flatMap { Calendar.current.isDate($0.start, inSameDayAs: date) ? $0 : nil } }

    /// In a Smart Stack, the widget with something to say comes to the top.
    var relevance: TimelineEntryRelevance? {
        guard isLive, let r = reading else { return TimelineEntryRelevance(score: 1) }
        if snapshot.lowAhead || r.zone == .low { return TimelineEntryRelevance(score: 100) }
        if r.zone == .high || snapshot.trend?.isFast == true { return TimelineEntryRelevance(score: 60) }
        return TimelineEntryRelevance(score: snapshot.activeDose(at: date) == nil ? 10 : 30)
    }

    init(date: Date, snapshot: Snapshot, almanac: Almanac = .empty, units: Int = 4, saved: Dose? = nil) {
        self.date = date
        self.snapshot = snapshot
        self.almanac = almanac
        self.units = units
        self.saved = saved
    }

    static var sample: Moment { Moment(date: Date(), snapshot: .sample, almanac: .sample, units: 6) }
}

/// The app refreshes the widgets itself when a reading or a dose changes the picture. The timeline holds what changes
/// by itself, and asks again later in case iOS put the app's own request off.
struct MomentProvider: TimelineProvider {
    var kind: WidgetKind

    func placeholder(in context: Context) -> Moment { .sample }

    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        let now = Date(), s = SharedBox.read()
        completion(context.isPreview && !s.isLive(at: now) ? .sample : moments(s, at: [now])[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let now = Date(), s = SharedBox.read()
        let wait: TimeInterval = WidgetKind.readings.contains(kind) ? 20 * 60 : 3 * 3600
        completion(Timeline(entries: moments(s, at: kind.times(s, now: now)), policy: .after(now.addingTimeInterval(wait))))
    }

    private func moments(_ s: Snapshot, at times: [Date]) -> [Moment] {
        let almanac = SharedBox.almanac(), logs = [.dose, .pad, .board].contains(kind)
        return times.map { t in
            guard logs else { return Moment(date: t, snapshot: s, almanac: almanac) }
            let undo = DosePad.undoable(now: t)
            return Moment(date: t, snapshot: s, almanac: almanac, units: DosePad.current(usual: s.usualUnits, now: t), saved: s.doses.last { $0.id == undo })
        }
    }
}

/// Every widget is one provider and one face that knows its size.
@MainActor
func widget<Face: View>(_ kind: WidgetKind, _ name: String, _ about: String, _ sizes: [WidgetFamily], @ViewBuilder _ face: @escaping (Moment, WidgetFamily) -> Face) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind.rawValue, provider: MomentProvider(kind: kind)) { moment in
        Sized { family in face(moment, family) }.arabic().paper()
    }
    .configurationDisplayName(name)
    .description(about)
    .supportedFamilies(sizes)
    .contentMarginsDisabled()
}

private struct Sized<Face: View>: View {
    @Environment(\.widgetFamily) private var family
    /// The room iOS keeps free along the edges. The round ones do without it, as Apple's own do: it would take 16 of their 74 points.
    @Environment(\.widgetContentMargins) private var margins
    @ViewBuilder var face: (WidgetFamily) -> Face
    var body: some View { face(family).padding(family == .accessoryCircular ? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0) : margins) }
}

/// A round Lock Screen widget. Phones give it from 68 to 76 points, so everything in it is drawn to scale: `k` is 1 at 76.
struct Round<Content: View>: View {
    @ViewBuilder var content: (_ k: CGFloat) -> Content

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack {
                AccessoryWidgetBackground()
                content(side / 76)
            }
            .frame(width: side, height: side)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }
}

extension View {
    /// Widgets follow the app: Arabic, right to left, Western digits.
    func arabic() -> some View {
        environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian"))
    }

    func paper() -> some View { containerBackground(Theme.paper, for: .widget) }
}

/// The number with its arrow. An older number steps back and offers to be refreshed.
struct ReadingLine: View {
    @Environment(\.look) private var look
    var moment: Moment
    var size: CGFloat
    var refreshes = true

    var body: some View {
        HStack(alignment: .center, spacing: size * 0.14) {
            Text(moment.age == .gone ? "---" : moment.reading?.display ?? "---")
                .font(Theme.number(size))
                .foregroundStyle(moment.isLive ? look.ink : look.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .accessibilityLabel(said)
            if moment.isLive {
                TrendArrow(trend: moment.snapshot.trend, size: size * 0.42, color: look.tint(moment.reading?.zone)).accessibilityHidden(true)
            } else if refreshes, moment.snapshot.date != nil {
                RefreshButton(size: min(40, max(28, size * 0.7)))
            }
        }
    }

    private var said: String {
        switch moment.age {
        case .live: return "السكر \(moment.reading?.display ?? "")، \(moment.snapshot.trend?.label ?? "")"
        case .ageing: return "آخر قراءة \(moment.reading?.display ?? "")"
        case .gone: return "لا توجد قراءة حالية"
        }
    }
}

/// A press refreshes at once: iOS does not count it against what a widget may use in a day.
struct RefreshButton: View {
    @Environment(\.look) private var look
    var size: CGFloat = 32

    var body: some View {
        Button(intent: RefreshIntent()) {
            Image(systemName: "arrow.clockwise").font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(look.dose)
                .frame(width: size, height: size).background(look.key, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("حدّث القراءة")
    }
}

/// The word beside the number: where it is heading, or that it is old.
struct TrendWord: View {
    @Environment(\.look) private var look
    var moment: Moment
    var size: CGFloat = 14

    var body: some View {
        Text(moment.isLive ? moment.snapshot.trend?.label ?? "بلا اتجاه بعد" : moment.age == .ageing ? "آخر قراءة" : "لا قراءة حالية")
            .font(Theme.fixed(size, .bold))
            .foregroundStyle(moment.isLive ? look.ink : moment.age == .ageing ? look.soft : look.low)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

/// The line under the number: what is coming, or how old the last reading is.
struct ComingLine: View {
    @Environment(\.look) private var look
    var moment: Moment
    var size: CGFloat = 13
    /// Where no word stands above it to say that the reading is the last one.
    var isAlone = false

    var body: some View {
        Group {
            switch moment.age {
            case .ageing:
                if let r = moment.reading { Text(Say.line(isAlone ? "آخر قراءة" : "الساعة", Say.clock(r.date))).foregroundStyle(look.ink) }
            case .gone:
                if let r = moment.reading { Text("آخر قراءة \(r.display) الساعة \(Say.clock(r.date))") } else { Text("افتح سكري لتبدأ القراءة") }
            case .live:
                if moment.snapshot.lowAhead, let p = moment.snapshot.lowHour {
                    Label("احتمال هبوط \(Say.percent(p))", systemImage: "arrow.down.circle.fill").foregroundStyle(look.low)
                } else if let next = moment.snapshot.inHalfHour {
                    Text("بعد نصف ساعة \(next)")
                }
            }
        }
        .font(Theme.fixed(size, .medium))
        .foregroundStyle(look.soft)
        .lineLimit(moment.age == .gone ? 2 : 1)
        .minimumScaleFactor(0.75)
    }
}
