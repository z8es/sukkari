import SwiftUI
import WidgetKit

// MARK: What is left of a dose

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.countdown, "مدة الجرعة", "كم باقي على جرعتك ومتى تنتهي.", [.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline]) { moment, family in
            CountdownFace(moment: moment, family: family).widgetURL(SharedBox.dialURL)
        }
    }
}

struct CountdownFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    private var active: [Dose] { moment.snapshot.activeDoses(at: moment.date) }
    private var span: TimeInterval { Double(moment.snapshot.doseMinutes) * 60 }

    var body: some View {
        if let dose = active.last {
            let end = dose.date.addingTimeInterval(span), left = Say.left(end.timeIntervalSince(moment.date)), passed = moment.date.timeIntervalSince(dose.date) / span
            switch family {
            case .accessoryInline: Label("\(Say.units(dose.units, subject: true)) حتى \(Say.clock(end))", systemImage: "syringe")
            case .accessoryCircular: circle(dose, left, passed)
            case .accessoryRectangular: rectangle(dose, end, left, passed)
            default: small(dose, end, left, passed)
            }
        } else {
            switch family {
            case .accessoryInline: Label("لا جرعة تعمل", systemImage: "syringe")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 2) {
                        Image(systemName: "syringe").font(.system(size: 19, weight: .semibold))
                        Text("سجّل").font(Theme.fixed(11, .bold))
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 3) {
                    Text("لا جرعة تعمل").font(Theme.fixed(15, .bold)).widgetAccentable()
                    if let last = moment.snapshot.doses.last { Text("آخرها \(Say.units(last.units)) \(Say.clock(last.date))").font(Theme.fixed(12)) }
                    Text("اضغط لتسجّل").font(Theme.fixed(12))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default: none
            }
        }
    }

    /// The newest dose, and any before it that is still working.
    private func units(_ dose: Dose) -> String {
        active.count > 1 ? "\(dose.units) وقبلها \(active.dropLast().map { "\($0.units)" }.joined(separator: " و"))" : Say.units(dose.units, subject: true)
    }

    private func small(_ dose: Dose, _ end: Date, _ left: String, _ passed: Double) -> some View {
        ZStack {
            DoseArc(passed: passed)
            VStack(spacing: 0) {
                Text("باقي").font(Theme.fixed(12, .medium)).foregroundStyle(look.soft)
                Text(left).font(Theme.number(36)).foregroundStyle(look.ink).frame(height: 38)
                Text(units(dose)).font(Theme.fixed(13, .bold)).foregroundStyle(look.dose)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 20)
        }
        .overlay(alignment: .bottom) { Text("حتى \(Say.clock(end))").font(Theme.fixed(11, .medium)).foregroundStyle(look.soft).fixedSize() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("جرعة \(Say.units(dose.units))، باقي \(left)، حتى \(Say.clock(end))")
    }

    private var none: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: "syringe").font(.system(size: 18, weight: .semibold)).foregroundStyle(look.onButton).frame(width: 40, height: 40).background(look.button, in: Circle())
            Spacer(minLength: 0)
            Text("لا جرعة تعمل").font(Theme.fixed(15, .bold)).foregroundStyle(look.ink)
            Text(moment.snapshot.doses.last.map { "آخرها \(Say.units($0.units)) \(Say.clock($0.date))" } ?? "اضغط لتسجّل جرعتك").font(Theme.fixed(12)).foregroundStyle(look.soft)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func circle(_ dose: Dose, _ left: String, _ passed: Double) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            DoseArc(passed: passed, width: 6, gap: 0).padding(1).widgetAccentable()
            VStack(spacing: -2) {
                Text(left).font(Theme.number(19))
                Text(Say.units(dose.units, subject: true)).font(Theme.fixed(10, .bold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 10)
        }
    }

    private func rectangle(_ dose: Dose, _ end: Date, _ left: String, _ passed: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(active.count > 1 ? "\(units(dose)) تعمل" : dose.units == 2 ? "وحدتان تعملان" : "\(Say.units(dose.units, subject: true)) تعمل").font(Theme.fixed(14, .bold)).widgetAccentable()
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(look.track)
                    Capsule().fill(look.dose).frame(width: max(7, g.size.width * CGFloat(1 - min(max(passed, 0), 1))))
                }
            }
            .frame(height: 7)
            Text("باقي \(left)، حتى \(Say.clock(end))").font(Theme.fixed(12))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: The coming hour

struct HourWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.hour, "الساعة القادمة", "أين يتجه سكرك بعد نصف ساعة وساعة، واحتمال الهبوط.", [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular]) { HourFace(moment: $0, family: $1) }
    }
}

struct HourFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    private var s: Snapshot { moment.snapshot }
    private var risk: Double { s.lowHour ?? 0 }
    private var knows: Bool { moment.age != .gone && s.ahead.count >= 12 && s.lowHour != nil }

    /// An older forecast is still about its own hour, so it goes by the clock instead of by "now".
    private var names: [String] {
        guard !moment.isLive, let d = s.date else { return ["الآن", "30 د", "ساعة"] }
        return [0.0, 30, 60].map { Say.time(d.addingTimeInterval($0 * 60)) }
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circle
        case .accessoryRectangular: rectangle
        case .systemMedium: medium
        default: small
        }
    }

    @ViewBuilder private var small: some View {
        if knows {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    title
                    Spacer(minLength: 0)
                    if !moment.isLive { RefreshButton(size: 26) }
                }
                .frame(height: moment.isLive ? 18 : 26)
                Fan(snapshot: s).padding(.top, 2)
                FanNames(names: names).frame(height: 14)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(said)
        } else { OldReading(moment: moment) }
    }

    @ViewBuilder private var medium: some View {
        if knows {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    TrendWord(moment: moment)
                    ReadingLine(moment: moment, size: 52).frame(height: 54)
                    Spacer(minLength: 0)
                    Text("\(moment.isLive ? "خلال ساعة" : "حتى \(names[2])") بين \(s.ahead[11].low) و\(s.ahead[11].high)").font(Theme.fixed(12)).foregroundStyle(look.soft)
                    Text("احتمال هبوط \(Say.percent(risk))").font(Theme.fixed(13, .bold)).foregroundStyle(s.lowAhead ? look.low : look.ink)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 0) {
                    Fan(snapshot: s)
                    FanNames(names: names).frame(height: 14)
                }
                .frame(maxWidth: .infinity)
            }
        } else { OldReading(moment: moment) }
    }

    private var title: some View {
        Text(s.lowAhead ? "احتمال هبوط \(Say.percent(risk))" : moment.isLive ? "الساعة القادمة" : "من \(names[0]) إلى \(names[2])").font(Theme.fixed(14, .bold)).foregroundStyle(s.lowAhead ? look.low : look.ink).lineLimit(1).minimumScaleFactor(0.8)
    }

    private var said: String { (moment.isLive ? "" : "من قراءة الساعة \(names[0]): ") + "بعد نصف ساعة \(s.ahead[5].mid)، وبعد ساعة \(s.ahead[11].mid)، واحتمال هبوط \(Say.percent(risk))" }

    private var circle: some View {
        ZStack {
            AccessoryWidgetBackground()
            if knows {
                Gauge(value: min(max(risk, 0), 1)) { Text("هبوط").font(Theme.fixed(10, .bold)) } currentValueLabel: { Text(Say.percent(risk)).font(Theme.number(17)) }
                    .gaugeStyle(.accessoryCircular)
                    .widgetAccentable()
                    .opacity(moment.isLive ? 1 : 0.6)
            } else { ClockMark() }
        }
    }

    @ViewBuilder private var rectangle: some View {
        if knows {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    stop(s.mgdl ?? 0, names[0])
                    next
                    stop(s.ahead[5].mid, names[1])
                    next
                    stop(s.ahead[11].mid, names[2])
                }
                .environment(\.layoutDirection, .leftToRight)
                Text("احتمال هبوط \(Say.percent(risk))").font(Theme.fixed(12, s.lowAhead ? .bold : .regular)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { OldReading(moment: moment, isAccessory: true) }
    }

    private func stop(_ v: Int, _ name: String) -> some View {
        VStack(spacing: -1) {
            Text(GlucoseReading.display(v)).font(Theme.number(23)).widgetAccentable()
            Text(name).font(Theme.fixed(10))
        }
        .fixedSize()
    }

    private var next: some View { Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).frame(maxWidth: .infinity) }
}

/// Instead of a forecast made from an old reading.
struct OldReading: View {
    @Environment(\.look) private var look
    var moment: Moment
    var isAccessory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if isAccessory {
                Text("لا قراءة حالية").font(Theme.fixed(14, .bold)).widgetAccentable()
            } else {
                HStack {
                    Text("لا قراءة حالية").font(Theme.fixed(14, .bold)).foregroundStyle(look.low)
                    Spacer(minLength: 0)
                    if moment.snapshot.date != nil { RefreshButton() }
                }
                Spacer(minLength: 0)
            }
            Text(moment.reading.map { "آخرها \($0.display) الساعة \(Say.clock($0.date))" } ?? "افتح سكري لتبدأ القراءة").font(Theme.fixed(12)).foregroundStyle(look.soft)
        }
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The same on a small lock screen circle.
struct ClockMark: View {
    var body: some View { Image(systemName: "clock").font(.system(size: 20, weight: .semibold)).accessibilityLabel("لا قراءة حالية") }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.today, "يومي", "يومك في 24 ساعة: وقتك في النطاق وجرعاتك وهبوطاتك.", [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular]) { TodayFace(moment: $0, family: $1).widgetURL(SharedBox.insightsURL) }
    }
}

struct TodayFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    private var day: DayStrip? { moment.today }
    private var share: String { day.map { "\($0.inRange)%" } ?? "--" }
    private var lows: String { (day?.lows ?? 0) == 0 ? "بلا هبوط" : day?.lows == 1 ? "هبوط واحد" : Say.lows(day?.lows ?? 0, subject: true) }
    private var doses: [Dose] { moment.snapshot.doses.filter { Calendar.current.isDate($0.date, inSameDayAs: moment.date) } }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                DayRing(strip: day, now: moment.date, width: 7, namesHours: false).padding(1)
                VStack(spacing: -2) {
                    Text(share).font(Theme.number(18)).widgetAccentable()
                    Text("يومي").font(Theme.fixed(10, .bold))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 11)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 5) {
                Text("اليوم \(share) في النطاق").font(Theme.fixed(14, .bold)).widgetAccentable()
                if let day { DayBar(strip: day, hand: hand).frame(height: 14) }
                Text(day.map { "\(lows)، والمتوسط \($0.mean)" } ?? "لا قراءات اليوم بعد").font(Theme.fixed(12))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 18) {
                ring.aspectRatio(1, contentMode: .fit)
                VStack(spacing: 0) {
                    Fact(name: "المتوسط", value: day.map { "\($0.mean)" } ?? "--")
                    Divider().overlay(look.line)
                    Fact(name: "أقل قراءة", value: day.map { GlucoseReading.display($0.lowest) } ?? "--", isLow: (day?.lowest ?? 100) < 70)
                    Divider().overlay(look.line)
                    Fact(name: "الجرعات", value: "\(doses.count)", more: doses.isEmpty ? nil : Say.units(doses.reduce(0) { $0 + $1.units }, subject: true))
                    Divider().overlay(look.line)
                    Fact(name: "أمس في النطاق", value: yesterday.map { "\($0.inRange)%" } ?? "--")
                }
            }
        default: ring
        }
    }

    private var hand: Double { moment.date.timeIntervalSince(Calendar.current.startOfDay(for: moment.date)) / 86400 }
    private var yesterday: DayStrip? { moment.almanac.days.last { Calendar.current.isDate($0.start.addingTimeInterval(36 * 3600), inSameDayAs: moment.date) } }

    private var ring: some View {
        ZStack {
            DayRing(strip: day, doses: doses, now: moment.date)
            VStack(spacing: -1) {
                Text(share).font(Theme.number(31)).foregroundStyle(look.ink)
                Text("اليوم في النطاق").font(Theme.fixed(11, .medium)).foregroundStyle(look.soft)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 20)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("اليوم \(share) في النطاق، \(lows)")
    }
}

/// A name and its number, across the widget.
struct Fact: View {
    @Environment(\.look) private var look
    var name: String
    var value: String
    var more: String?
    var isLow = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(Theme.fixed(13)).foregroundStyle(look.soft)
            Spacer(minLength: 4)
            if let more { Text(more).font(Theme.fixed(12)).foregroundStyle(look.soft) }
            Text(value).font(Theme.fixed(17, .bold)).foregroundStyle(isLow ? look.low : look.ink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: The night

struct NightWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.night, "ليلتي", "قبل النوم: احتمال الهبوط. وبعد ما تصحى: كيف كانت ليلتك.", [.systemSmall, .systemMedium, .accessoryRectangular]) { NightFace(moment: $0, family: $1).widgetURL(SharedBox.insightsURL) }
    }
}

struct NightFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    private var s: Snapshot { moment.snapshot }
    private var night: Almanac.Night? { moment.almanac.nights.last { Calendar.current.isDate($0.morning, inSameDayAs: moment.date) } }
    private var past: [Almanac.Night] { moment.almanac.nights }

    /// Only in the hours the estimate was tested on, and only from a recent reading.
    private var risk: Double? {
        guard moment.hour >= 21 || moment.hour < 4, let d = s.date, moment.date.timeIntervalSince(d) < 45 * 60 else { return nil }
        return s.nightRisk
    }

    var body: some View {
        switch family {
        case .accessoryRectangular: rectangle
        case .systemMedium:
            HStack(spacing: 18) {
                summary.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 4) {
                    Text(past.isEmpty ? "تظهر لياليك هنا" : "أقل قراءة في آخر \(Say.nights(past.count))").font(Theme.fixed(12)).foregroundStyle(look.soft).lineLimit(1).minimumScaleFactor(0.8)
                    if past.isEmpty { Spacer(minLength: 0) } else { Soundings(nights: past) }
                }
                .frame(maxWidth: .infinity)
            }
        default: summary
        }
    }

    @ViewBuilder private var summary: some View {
        if let risk { tonight(risk) } else if let night { last(night) } else { waiting }
    }

    private func tonight(_ p: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("الليلة").font(Theme.fixed(14, .bold)).foregroundStyle(look.ink)
            Spacer(minLength: 0)
            Text(Say.percent(p)).font(Theme.number(50)).foregroundStyle(p >= 0.45 ? look.low : look.ink).frame(height: 50)
            Text("احتمال هبوط قبل 8 ص").font(Theme.fixed(13, .medium)).foregroundStyle(look.ink)
            Spacer(minLength: 0)
            Text(record).font(Theme.fixed(11)).foregroundStyle(look.soft)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var record: String { s.nights == 0 ? "" : "هبوط في \(s.nightsWithLow) من آخر \(Say.nights(s.nights))" }

    private func verdict(_ n: Almanac.Night) -> String {
        let name = n.isOver || moment.hour >= 8 ? "ليلتك" : "ليلتك حتى الآن"
        return n.lows == 0 ? "\(name) بلا هبوط" : "\(name) فيها \(Say.lows(n.lows, subject: true))"
    }

    private func last(_ n: Almanac.Night) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verdict(n)).font(Theme.fixed(14, .bold)).foregroundStyle(n.lows == 0 ? look.land : look.low)
            Text("أقلها \(GlucoseReading.display(n.lowest)) الساعة \(Say.clock(n.lowestAt))").font(Theme.fixed(12)).foregroundStyle(look.soft)
            NightLine(values: moment.almanac.nightLine, whole: quarters).padding(.top, 4)
            AxisNames(names: [.init(at: 0, text: Say.clock(minute: moment.almanac.bedtime)), .init(at: 1, text: Say.clock(minute: 480))])
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }

    /// Quarter hours from bedtime to 8 am.
    private var quarters: Int {
        let b = moment.almanac.bedtime, begin = b >= 720 ? b - 1440 : b
        return (480 - begin + 14) / 15
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "moon.zzz").font(.system(size: 22, weight: .semibold)).foregroundStyle(look.soft)
            Spacer(minLength: 0)
            Text("تظهر هنا أول ليلة فيها قراءات كافية").font(Theme.fixed(13)).foregroundStyle(look.soft).lineLimit(3).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var rectangle: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let risk {
                Text("الليلة: احتمال هبوط \(Say.percent(risk))").font(Theme.fixed(14, .bold)).widgetAccentable()
                Text("قبل 8 ص").font(Theme.fixed(12))
                Text(record).font(Theme.fixed(12))
            } else if let night {
                Text(verdict(night)).font(Theme.fixed(14, .bold)).widgetAccentable()
                Text("أقلها \(GlucoseReading.display(night.lowest)) الساعة \(Say.clock(night.lowestAt))").font(Theme.fixed(12))
                Text(record).font(Theme.fixed(12))
            } else {
                Text("ليلتي").font(Theme.fixed(14, .bold)).widgetAccentable()
                Text("تظهر بعد أول ليلة").font(Theme.fixed(12))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
