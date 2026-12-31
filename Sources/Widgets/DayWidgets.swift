import SwiftUI
import WidgetKit

// MARK: The week as a map

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.week, "خريطة الأسبوع", "أيامك فوق بعض على ساعة واحدة: الوقت الذي يتكرر فيه الهبوط يظهر كعمود.", [.systemMedium, .systemLarge]) {
            WeekFace(moment: $0, large: $1 == .systemLarge).widgetURL(SharedBox.insightsURL)
        }
    }
}

extension Moment {
    /// The finished days, then today.
    func days(_ n: Int) -> [DayStrip] {
        let start = Calendar.current.startOfDay(for: date)
        return Array((almanac.days.filter { $0.start < start } + [today].compactMap { $0 }).suffix(n))
    }
}

struct WeekFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var large: Bool

    var body: some View {
        let days = moment.days(large ? 14 : 7)
        if days.isEmpty {
            Text("تمتلئ الخريطة يوماً بعد يوم من قراءات حساسك.").font(Theme.fixed(14)).foregroundStyle(look.soft).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if large {
            VStack(spacing: 12) {
                header(days)
                WeekMap(days: days, now: moment.date).frame(maxHeight: CGFloat(days.count) * 22 + 14)
                if days.count < 10 { Spacer(minLength: 0) }
            }
        } else {
            WeekMap(days: days, now: moment.date).frame(maxHeight: CGFloat(days.count) * 24 + 14)
        }
    }

    private func share(_ d: some Collection<DayStrip>) -> String {
        guard !d.isEmpty else { return "--" }
        let total: Int = d.reduce(0) { $0 + $1.inRange }
        let mean = Double(total) / Double(d.count)
        return "\(Int(mean.rounded()))%"
    }

    private func header(_ days: [DayStrip]) -> some View {
        let lows = days.reduce(0) { $0 + $1.lows }
        return HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("آخر \(Say.days(days.count)) في النطاق").font(Theme.fixed(13, .medium)).foregroundStyle(look.soft)
                Text(share(days)).font(Theme.number(42)).foregroundStyle(look.ink).frame(height: 44)
            }
            Spacer(minLength: 8)
            HStack(alignment: .bottom, spacing: 16) {
                small("\(lows)", "مرات هبوط", look: lows == 0 ? look.ink : look.low)
                if days.count > 7 {
                    small(share(days.suffix(7)), "هذا الأسبوع", look: look.ink)
                    small(share(days.dropLast(7)), "الذي قبله", look: look.ink)
                }
            }
        }
        .lineLimit(1)
    }

    private func small(_ value: String, _ name: String, look color: Color) -> some View {
        VStack(spacing: 0) {
            Text(value).font(Theme.fixed(18, .bold)).foregroundStyle(color)
            Text(name).font(Theme.fixed(11)).foregroundStyle(look.soft)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Today against the usual day

struct TypicalWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.typical, "يومك مقابل معتادك", "خط اليوم فوق المعتاد في آخر 30 يوماً، والفرق بينهما الآن.", [.systemMedium, .systemLarge]) {
            TypicalFace(moment: $0, large: $1 == .systemLarge).widgetURL(SharedBox.insightsURL)
        }
    }
}

struct TypicalFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var large: Bool

    private var bands: [Almanac.Band] { moment.almanac.typical }

    private var word: String {
        guard moment.isLive, let v = moment.snapshot.mgdl, let usual = moment.almanac.usual(at: moment.date) else { return "يومك مقابل معتادك" }
        if v > usual.high { return "أعلى من معتادك بـ \(v - usual.mid)" }
        if v < usual.low { return "أقل من معتادك بـ \(usual.mid - v)" }
        return "قريب من معتادك"
    }

    var body: some View {
        if bands.count < 24 {
            Text("يحتاج أياماً من القراءات ليعرف يومك المعتاد.").font(Theme.fixed(14)).foregroundStyle(look.soft).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: large ? 8 : 4) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        if large { ReadingLine(moment: moment, size: 44).frame(height: 44) }
                        Text(word).font(Theme.fixed(large ? 16 : 14, .bold)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 0)
                    key(look.ink, "اليوم")
                    key(look.land.opacity(look.oneTone ? 0.5 : 0.85), "المعتاد")
                }
                TypicalChart(bands: bands, line: moment.today == nil ? [] : moment.snapshot.line, doses: large ? doses : [])
                AxisNames.day
                if large, let least = bands.min(by: { $0.low < $1.low }) {
                    Text("أخفض وقت في يومك المعتاد قرب \(Say.clock(minute: least.minute))").font(Theme.fixed(13)).foregroundStyle(look.soft).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }

    private var doses: [Dose] { moment.snapshot.doses.filter { Calendar.current.isDate($0.date, inSameDayAs: moment.date) } }

    private func key(_ color: Color, _ name: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 12, height: 3)
            Text(name).font(Theme.fixed(11)).foregroundStyle(look.soft)
        }
        .fixedSize()
    }
}

// MARK: Expected A1c

struct A1cWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.a1c, "التراكمي المتوقع", "تقدير نتيجة المختبر من قراءاتك، ومتوسط سكرك كل أسبوع.", [.systemSmall, .systemMedium, .accessoryCircular]) { A1cFace(moment: $0, family: $1).widgetURL(SharedBox.insightsURL) }
    }
}

struct A1cFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    private var a: Almanac.A1c? { moment.almanac.a1c }
    private var ready: Almanac.A1c? { a.flatMap { $0.isReady ? $0 : nil } }
    private func say(_ v: Double) -> String { String(format: "%.1f", v) + "%" }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let ready {
                    Gauge(value: min(max(ready.value, 5), 9), in: 5...9) { Text("تراكمي").font(Theme.fixed(9, .bold)) } currentValueLabel: { Text(say(ready.value)).font(Theme.number(16)) }
                        .gaugeStyle(.accessoryCircular)
                        .widgetAccentable()
                } else {
                    VStack(spacing: 0) {
                        Text("\(a?.days ?? 0)/14").font(Theme.fixed(17, .bold))
                        Text("يوم").font(Theme.fixed(10, .bold))
                    }
                }
            }
        case .systemMedium:
            HStack(spacing: 18) {
                estimate.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text("متوسط سكرك كل أسبوع").font(Theme.fixed(12, .medium)).foregroundStyle(look.soft).lineLimit(1).minimumScaleFactor(0.8)
                    if moment.almanac.weeks.filter({ $0 > 0 }).count > 1 {
                        WeeksLine(weeks: moment.almanac.weeks)
                        AxisNames(names: [.init(at: 0, text: "قبل 12 أسبوعاً"), .init(at: 1, text: "الآن")])
                    } else {
                        Text("يبدأ الخط بعد أسبوعين.").font(Theme.fixed(13)).foregroundStyle(look.soft).frame(maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        default: estimate
        }
    }

    private var estimate: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("التراكمي المتوقع").font(Theme.fixed(14, .bold)).foregroundStyle(look.ink)
            if let ready {
                Text(say(ready.value)).font(Theme.number(44)).foregroundStyle(look.ink).frame(height: 48)
                ScaleBar(value: ready.value)
                Spacer(minLength: 0)
                Text(change(ready)).font(Theme.fixed(12)).foregroundStyle(look.soft)
            } else {
                Spacer(minLength: 0)
                Text("\(a?.days ?? 0) من 14").font(Theme.number(30)).foregroundStyle(look.ink)
                Text("يوماً من القراءات ليظهر").font(Theme.fixed(12)).foregroundStyle(look.soft)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func change(_ a: Almanac.A1c) -> String {
        guard let before = a.before else { return "من آخر \(Say.days(a.days))" }
        return say(before) == say(a.value) ? "مثل ما كان قبل شهر" : "كان \(say(before)) قبل شهر"
    }
}

// MARK: The sensor

struct SensorWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.sensor, "عمر الحساس", "كم باقي على حساسك، لتجهّز الجديد قبل أن ينتهي.", [.systemSmall, .accessoryCircular, .accessoryInline]) { SensorFace(moment: $0, family: $1) }
    }
}

struct SensorFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    private var start: Date? { moment.snapshot.sensorStart }
    private var end: Date? { moment.snapshot.sensorEnd }

    var body: some View {
        if let start, let end, end > start {
            let left = end.timeIntervalSince(moment.date), days = max(1, Int((end.timeIntervalSince(start) / 86400).rounded())), gone = moment.date.timeIntervalSince(start) / 86400
            switch family {
            case .accessoryInline: Label(left > 0 ? "الحساس: \(Say.span(left))" : "انتهى وقت الحساس", systemImage: "sensor.tag.radiowaves.forward")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    SensorRing(days: days, gone: gone, width: 6).padding(1)
                    VStack(spacing: -2) {
                        Text(short(left).0).font(Theme.number(20)).widgetAccentable()
                        Text(short(left).1).font(Theme.fixed(10, .bold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 10)
                }
            default:
                ZStack {
                    SensorRing(days: days, gone: gone)
                    VStack(spacing: 1) {
                        Text(left > 0 ? "باقي للحساس" : "انتهى وقته").font(Theme.fixed(11, .medium)).foregroundStyle(look.soft)
                        Text(left > 0 ? Say.span(left) : "بدّله").font(Theme.number(26)).foregroundStyle(left < 86400 ? look.high : look.ink)
                        Text(Say.line(Say.weekday(end, now: moment.date), Say.clock(end))).font(Theme.fixed(11, .medium)).foregroundStyle(look.soft)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, 17)
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            switch family {
            case .accessoryInline: Label("بانتظار الحساس", systemImage: "sensor.tag.radiowaves.forward")
            case .accessoryCircular: ZStack { AccessoryWidgetBackground(); Image(systemName: "sensor.tag.radiowaves.forward").font(.system(size: 22)) }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "sensor.tag.radiowaves.forward").font(.system(size: 22, weight: .semibold)).foregroundStyle(look.soft)
                    Spacer(minLength: 0)
                    Text("يظهر عمر الحساس مع أول قراءة منه").font(Theme.fixed(13)).foregroundStyle(look.soft).lineLimit(3).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }

    /// For the circle: a number and its word.
    private func short(_ left: TimeInterval) -> (String, String) {
        let h = Int(left / 3600)
        if left <= 0 { return ("0", "انتهى") }
        return h >= 48 ? ("\(h / 24)", h / 24 <= 10 ? "أيام" : "يوماً") : ("\(h)", (3...10).contains(h) ? "ساعات" : "ساعة")
    }
}

// MARK: Everything on one board

struct BoardWidget: Widget {
    private static var sizes: [WidgetFamily] {
        if #available(iOS 27.0, *) { return [.systemLarge, .systemExtraLargePortrait] }
        return [.systemLarge]
    }

    var body: some WidgetConfiguration {
        widget(.board, "لوحة سكري", "القراءة والتوقع ويومك وجرعتك والتسجيل في مكان واحد.", Self.sizes) { BoardFace(moment: $0, isPage: $1 != .systemLarge) }
    }
}

struct BoardFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    /// A whole Home Screen page, from iOS 27.
    var isPage: Bool

    var body: some View {
        VStack(spacing: isPage ? 14 : 10) {
            HStack(spacing: 12) {
                ReadingLine(moment: moment, size: isPage ? 66 : 56).frame(height: isPage ? 66 : 56)
                VStack(alignment: .leading, spacing: 2) {
                    TrendWord(moment: moment, size: isPage ? 17 : 15)
                    ComingLine(moment: moment, size: isPage ? 14 : 13)
                }
                Spacer(minLength: 0)
            }
            Curve(moment: moment).frame(minHeight: isPage ? 110 : 90)
            facts
            if isPage {
                let days = moment.days(7)
                if !days.isEmpty { WeekMap(days: days, now: moment.date).frame(height: CGFloat(days.count) * 16 + 12) }
                if let saved = moment.saved { SavedDose(dose: saved, wide: true).frame(height: 90) } else { Pad(moment: moment).frame(height: 90) }
            } else {
                UnitKeys(moment: moment, stacked: false).frame(height: 46)
            }
        }
    }

    private var facts: some View {
        let dose = moment.snapshot.activeDose(at: moment.date)
        let left = dose.map { Say.left($0.date.addingTimeInterval(Double(moment.snapshot.doseMinutes) * 60).timeIntervalSince(moment.date)) }
        let a = moment.almanac.a1c.flatMap { $0.isReady ? $0 : nil }
        return HStack(spacing: 0) {
            fact(moment.today.map { "\($0.inRange)%" } ?? "--", "اليوم في النطاق", look.ink)
            bar
            fact(left ?? "--", dose.map { "باقي \(Say.units($0.units, subject: true))" } ?? "لا جرعة تعمل", dose == nil ? look.soft : look.dose)
            bar
            fact(a.map { String(format: "%.1f", $0.value) + "%" } ?? "--", "تراكمي متوقع", look.ink)
        }
        .frame(height: 42)
    }

    private var bar: some View { Rectangle().fill(look.line).frame(width: 1, height: 38) }

    private func fact(_ value: String, _ name: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(value).font(Theme.number(23)).foregroundStyle(color)
            Text(name).font(Theme.fixed(11)).foregroundStyle(look.soft)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
