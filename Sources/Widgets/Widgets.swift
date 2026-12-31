import AppIntents
import SwiftUI
import WidgetKit

// MARK: The reading

struct GlanceWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.glance, "سكري الآن", "القراءة والاتجاه وما بعد نصف ساعة.", [.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline]) { GlanceFace(moment: $0, family: $1) }
    }
}

struct GlanceFace: View {
    @Environment(\.look) private var look
    var moment: Moment
    var family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circle
        case .accessoryRectangular: rectangle
        default: small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                TrendWord(moment: moment, size: 13)
                Spacer(minLength: 0)
                if moment.isLive, let r = moment.reading { Text(Say.clock(r.date)).font(Theme.fixed(11)).foregroundStyle(look.soft).lineLimit(1).fixedSize() }
            }
            ReadingLine(moment: moment, size: 50).frame(height: 50)
            ComingLine(moment: moment)
            Spacer(minLength: 2)
            MiniProfile(history: moment.snapshot.history, from: moment.date.addingTimeInterval(-3 * 3600), to: moment.date, isLive: moment.isLive).frame(height: 34)
        }
    }

    private var inline: some View {
        Group {
            if moment.isLive, let r = moment.reading {
                Label(Say.line(r.display, moment.snapshot.trend?.label ?? ""), systemImage: moment.snapshot.trend?.symbol ?? "drop")
            } else if moment.age == .ageing, let r = moment.reading {
                Label("\(r.display) الساعة \(Say.clock(r.date))", systemImage: "clock")
            } else { Label("لا قراءة حالية", systemImage: "drop") }
        }
    }

    private var circle: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                if moment.isLive { TrendArrow(trend: moment.snapshot.trend, size: 13, color: look.ink) } else { Image(systemName: "clock").font(.system(size: 11, weight: .bold)) }
                Text(moment.age == .gone ? "---" : moment.reading?.display ?? "---").font(Theme.fixed(23, .bold)).minimumScaleFactor(0.6).widgetAccentable()
                    .opacity(moment.isLive ? 1 : 0.6)
            }
            .padding(5)
        }
    }

    private var rectangle: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(moment.age == .gone ? "---" : moment.reading?.display ?? "---").font(Theme.fixed(27, .bold)).widgetAccentable().opacity(moment.isLive ? 1 : 0.6)
                    if moment.isLive { TrendArrow(trend: moment.snapshot.trend, size: 14, color: look.ink) }
                }
                if moment.isLive {
                    if moment.snapshot.lowAhead, let p = moment.snapshot.lowHour { Text("هبوط \(Say.percent(p))").font(Theme.fixed(12, .bold)) }
                    else if let next = moment.snapshot.inHalfHour { Text("بعد 30 د: \(next)").font(Theme.fixed(12)) }
                } else if let r = moment.reading {
                    Text(moment.age == .ageing ? "من \(Say.clock(r.date))" : "\(r.display) الساعة \(Say.clock(r.date))").font(Theme.fixed(12, .bold))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: true, vertical: false)
            MiniProfile(history: moment.snapshot.history, ahead: moment.isLive ? moment.snapshot.ahead : [], from: moment.date.addingTimeInterval(-2 * 3600),
                        to: moment.date.addingTimeInterval(3600), showsBand: false, isLive: moment.isLive)
        }
    }
}

// MARK: The dose, without opening the app

struct DoseWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.dose, "سجّل الجرعة", "يبدأ من جرعتك المعتادة في هذا الوقت. عدّل الرقم وسجّل من الشاشة الرئيسية.", [.systemMedium, .systemSmall]) { DoseFace(moment: $0, small: $1 == .systemSmall) }
    }
}

struct DoseFace: View {
    var moment: Moment
    var small: Bool

    var body: some View {
        if small {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ReadingLine(moment: moment, size: 24)
                    Spacer(minLength: 0)
                    if moment.saved == nil { DoseClock(moment: moment, compact: true) }
                }
                .frame(height: 28)
                UnitKeys(moment: moment, stacked: true)
            }
        } else {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    TrendWord(moment: moment)
                    ReadingLine(moment: moment, size: 52).frame(height: 52)
                    ComingLine(moment: moment)
                    Spacer(minLength: 0)
                    DoseClock(moment: moment, compact: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                UnitKeys(moment: moment, stacked: true).frame(width: 150)
            }
        }
    }
}

/// Minus, the number, plus and save. After a save, the way back.
struct UnitKeys: View {
    @Environment(\.look) private var look
    var moment: Moment
    /// Two rows, or one for the wide board.
    var stacked: Bool

    var body: some View {
        if let saved = moment.saved {
            SavedDose(dose: saved, wide: !stacked)
        } else if stacked {
            VStack(spacing: 10) {
                HStack(spacing: 6) { minus; number; plus }.environment(\.layoutDirection, .leftToRight).frame(maxHeight: .infinity)
                save
            }
        } else {
            HStack(spacing: 10) {
                HStack(spacing: 6) { minus; number; plus }.frame(maxWidth: .infinity)
                save.environment(\.layoutDirection, .rightToLeft).frame(width: 118)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var number: some View {
        Text("\(moment.units)")
            .font(Theme.number(44)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.6)
            .contentTransition(.numericText(value: Double(moment.units)))
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Say.units(moment.units, subject: true))
    }

    private var minus: some View { Button(intent: StepUnitsIntent(-1)) { step("minus") }.buttonStyle(.plain).accessibilityLabel("أقل وحدة") }
    private var plus: some View { Button(intent: StepUnitsIntent(1)) { step("plus") }.buttonStyle(.plain).accessibilityLabel("أكثر وحدة") }
    private var save: some View {
        Button(intent: SaveDoseIntent(moment.units)) {
            Text("سجّل").font(Theme.fixed(17, .bold)).foregroundStyle(look.onButton)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(look.button, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func step(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(look.dose)
            .frame(width: 44, height: 44)
            .background(look.key, in: Circle())
            .contentShape(Circle())
    }
}

/// For five minutes after a dose is saved from a widget.
struct SavedDose: View {
    @Environment(\.look) private var look
    var dose: Dose
    var wide: Bool

    var body: some View {
        let done = Text("سُجّلت \(Say.units(dose.units, subject: true))").font(Theme.fixed(16, .bold)).foregroundStyle(look.ink)
        if wide {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(look.land)
                done.lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                undo.frame(width: 104)
            }
        } else {
            VStack(spacing: 6) {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(look.land)
                    done.lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                undo
            }
        }
    }

    private var undo: some View {
        Button(intent: UndoDoseIntent()) {
            Text("تراجع").font(Theme.fixed(17, .bold)).foregroundStyle(look.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(look.line, lineWidth: 1.5) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Time left on the newest dose.
struct DoseClock: View {
    @Environment(\.look) private var look
    var moment: Moment
    var compact: Bool

    var body: some View {
        if let d = moment.snapshot.activeDose(at: moment.date) {
            let end = d.date.addingTimeInterval(Double(moment.snapshot.doseMinutes) * 60)
            if compact {
                Label { Text("\(d.units)") } icon: { Image(systemName: "syringe") }
                    .font(Theme.fixed(13, .bold)).foregroundStyle(look.dose).labelStyle(.titleAndIcon)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(Say.units(d.units, subject: true)) حتى \(Say.clock(end))").font(Theme.fixed(12, .medium)).foregroundStyle(look.soft).lineLimit(1).minimumScaleFactor(0.8)
                    ProgressView(timerInterval: d.date...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(look.dose)
                }
            }
        } else if !compact {
            Text(moment.snapshot.doses.last.map { "آخر جرعة \(Say.units($0.units)) \(Say.clock($0.date))" } ?? "لا جرعة تعمل الآن")
                .font(Theme.fixed(12)).foregroundStyle(look.soft).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

// MARK: One press for a dose

struct PadWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.pad, "جرعة بضغطة", "من وحدة إلى 12. ضغطة واحدة على الرقم تسجّل الجرعة.", [.systemMedium]) { moment, _ in PadFace(moment: moment) }
    }
}

struct PadFace: View {
    @Environment(\.look) private var look
    var moment: Moment

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ReadingLine(moment: moment, size: 32)
                ComingLine(moment: moment, size: 12, isAlone: true)
                Spacer(minLength: 0)
                if moment.saved == nil { Text("اضغط جرعتك").font(Theme.fixed(12)).foregroundStyle(look.soft).fixedSize() }
            }
            .lineLimit(1)
            .frame(height: 32)
            if let saved = moment.saved { SavedDose(dose: saved, wide: true).frame(maxHeight: .infinity) } else { Pad(moment: moment) }
        }
    }
}

/// Twelve numbers that never move, so the thumb learns them. The usual one is outlined, except near a low.
struct Pad: View {
    @Environment(\.look) private var look
    var moment: Moment

    var body: some View {
        VStack(spacing: 6) {
            ForEach([1, 7], id: \.self) { first in
                HStack(spacing: 6) {
                    ForEach(first..<first + 6, id: \.self) { n in key(n) }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var usual: Int? { moment.isLive && !moment.snapshot.lowAhead && (moment.snapshot.mgdl ?? 0) >= 80 ? moment.snapshot.usualUnits : nil }

    private func key(_ n: Int) -> some View {
        Button(intent: SaveDoseIntent(n)) {
            Text("\(n)").font(Theme.number(22)).foregroundStyle(look.dose)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(look.key, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { if n == usual { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(look.dose, lineWidth: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("سجّل \(Say.units(n))")
    }
}

// MARK: The profile

struct ProfileWidget: Widget {
    var body: some WidgetConfiguration {
        widget(.profile, "المنحنى والتوقع", "آخر 3 ساعات، والساعة القادمة كما يتوقعها سكري.", [.systemMedium, .systemLarge]) { ProfileFace(moment: $0, large: $1 == .systemLarge) }
    }
}

struct ProfileFace: View {
    var moment: Moment
    var large: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 4) {
            HStack(alignment: .center, spacing: 10) {
                ReadingLine(moment: moment, size: large ? 64 : 40).frame(height: large ? 64 : 40)
                VStack(alignment: .leading, spacing: 1) {
                    TrendWord(moment: moment)
                    ComingLine(moment: moment)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                DialLink()
            }
            Curve(moment: moment)
            if large { DoseClock(moment: moment, compact: false) }
        }
    }
}

/// Three hours back and one ahead, with its times.
struct Curve: View {
    var moment: Moment

    var body: some View {
        VStack(spacing: 3) {
            MiniProfile(history: moment.snapshot.history, ahead: moment.isLive ? moment.snapshot.ahead : [], doses: moment.snapshot.doses,
                        from: moment.date.addingTimeInterval(-3 * 3600), to: moment.date.addingTimeInterval(ahead), isLive: moment.isLive)
            AxisNames(names: names)
        }
    }

    private var ahead: TimeInterval { moment.isLive ? 3700 : 300 }

    private var names: [AxisNames.Name] {
        let hours: [Double] = moment.isLive ? [-3, -2, -1, 0, 1] : [-3, -2, -1, 0]
        return hours.map { h in
            .init(at: (h + 3) * 3600 / (3 * 3600 + ahead), text: h == 0 ? "الآن" : Say.clock(moment.date.addingTimeInterval(h * 3600)))
        }
    }
}

/// Straight to the wheel in the app.
struct DialLink: View {
    @Environment(\.look) private var look
    var body: some View {
        Link(destination: SharedBox.dialURL) {
            Image(systemName: "syringe").font(.system(size: 16, weight: .semibold)).foregroundStyle(look.onButton).frame(width: 40, height: 40).background(look.button, in: Circle())
        }
        .accessibilityLabel("سجّل جرعة")
    }
}

// MARK: Control Center, the Lock Screen corner and the Action button

@available(iOS 18.0, *)
struct DoseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dose-control") {
            ControlWidgetButton(action: OpenDialIntent()) { Label("سجّل جرعة", systemImage: "syringe") }
        }
        .displayName("سجّل جرعة")
        .description("يفتح عجلة الجرعة مباشرة.")
    }
}
