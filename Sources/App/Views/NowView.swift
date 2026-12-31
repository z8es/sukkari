import SwiftUI

/// What matters this minute fills the first screenful: the number, today's range and swing, the next hour, the chart and the
/// dose wheel. Below it, one scroll away: the range and the swing over five stretches of time, the doses, and one finding.
struct NowView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("chartHours") private var hours = ChartHours.three.rawValue
    @State private var showsSettings = false
    /// The page holds still while the wheel turns.
    @State private var isTurning = false

    var body: some View {
        GeometryReader { space in
            let tight = space.size.height < 640
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 16) {
                        // Ticks on its own, so the age and the stale check stay right with no new reading.
                        TimelineView(.periodic(from: .now, by: 5)) { context in
                            minute(context.date, tight: tight, chart: min(340, max(tight ? 214 : 240, space.size.height - (tight ? 460 : 484)))) {
                                withAnimation(.snappy) { scroll.scrollTo(1, anchor: .top) }
                            }
                        }
                        BalanceCard().id(1)
                        DosesCard().id(2)
                        FindingCard().id(3)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(isTurning)
                // What scrolls away goes behind the clock, not under its digits.
                .overlay(alignment: .top) { Color.clear.frame(height: 0).background(Theme.paper, ignoresSafeAreaEdges: .top) }
                #if DEBUG
                .task {
                    guard Demo.has("demo") else { return }
                    hours = Demo.has("day") ? 24 : 3
                    if model.tab == .now, let n = Demo.section { try? await Task.sleep(for: .seconds(4)); scroll.scrollTo(n, anchor: .top) }
                }
                #endif
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(isPresented: $showsSettings) { SettingsView() }
        #if DEBUG
        .task { if Demo.has("settings") { showsSettings = true } }
        #endif
    }

    private func minute(_ now: Date, tight: Bool, chart: CGFloat, balance: @escaping () -> Void) -> some View {
        let reading = model.liveReading(at: now)
        return VStack(spacing: tight ? 8 : 10) {
            header(reading, now: now)
            if model.isMuted { muted }
            HStack(spacing: 10) {
                hero(reading, tight: tight)
                Spacer(minLength: 0)
                Glance(open: balance)
            }
            Outlook(reading: reading, now: now)
            HoursPicker(hours: $hours)
            ProfileChart(readings: model.recent, forecast: reading == nil ? nil : model.forecast, doses: model.doses, doseMinutes: model.settings.rules.doseMinutes, now: now, span: ChartHours(rawValue: hours) ?? .three)
                .frame(height: chart)
            DoseCard(now: now, isTurning: $isTurning)
        }
    }

    private func header(_ reading: GlucoseReading?, now: Date) -> some View {
        HStack(spacing: 8) {
            Image(systemName: reading == nil ? "antenna.radiowaves.left.and.right.slash" : "dot.radiowaves.left.and.right")
                .foregroundStyle(reading == nil ? Theme.low : Theme.land)
            Text(reading.map { "قراءة Dexcom G7 " + Say.ago($0.date, now: now) } ?? "لا توجد قراءة حالية")
                .font(Theme.sans(15, .medium, relativeTo: .subheadline))
                .foregroundStyle(Theme.soft)
            Spacer()
            Button { showsSettings = true } label: { Image(systemName: "gearshape").font(.system(size: 20)).foregroundStyle(Theme.ink).frame(width: 44, height: 44) }
                .accessibilityLabel("الإعدادات")
        }
        .frame(height: 40)
    }

    private var muted: some View {
        Button { model.unmute() } label: {
            HStack(spacing: 10) {
                Image(systemName: "bell.slash.fill")
                Text("التنبيهات متوقفة، فلن يصلك أي تحذير").lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text("شغّلها").underline()
            }
            .font(Theme.sans(15, .bold, relativeTo: .subheadline))
            .foregroundStyle(Theme.low)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.low.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func hero(_ reading: GlucoseReading?, tight: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(reading?.display ?? "---")
                .font(Theme.number(tight ? 80 : 94))
                .foregroundStyle(reading == nil ? Theme.soft : Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText(value: Double(reading?.mgdl ?? 0)))
                .animation(.snappy, value: reading?.mgdl)
                .frame(height: tight ? 76 : 86)
            VStack(alignment: .leading, spacing: 4) {
                TrendArrow(trend: reading == nil ? nil : Trend(rate: model.rate), size: 34, color: Theme.tint(reading?.zone))
                Text(reading == nil ? " " : Trend(rate: model.rate)?.label ?? "بلا اتجاه بعد")
                    .font(Theme.sans(17, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(verbatim: "mg/dL").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.map { "السكر \($0.display)، \(Trend(rate: model.rate)?.label ?? "")" } ?? "لا توجد قراءة حالية")
    }
}

/// Today's range and swing beside the number, each with its colour. A touch goes down to the five stretches and the goals.
struct Glance: View {
    @EnvironmentObject private var model: AppModel
    var open: () -> Void

    var body: some View {
        // The first hour after midnight says little about the day; the week stands in for it.
        let span = model.balance[.today]?.isEnough == true ? Span.today : .week
        if let s = model.balance[span], s.isEnough {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Text(span.label)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    }
                    .font(Theme.sans(13, .medium, relativeTo: .caption)).foregroundStyle(Theme.soft)
                    RangeBar(stats: s).frame(height: 8)
                    line("في النطاق", Stats.percent(s.inRange), s.rangeMark.color)
                    line("التذبذب", Stats.percent(s.cv), s.swingMark.color)
                }
                .frame(width: 108)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("\(span.label): \(Stats.percent(s.inRange)) في النطاق، والتذبذب \(Stats.percent(s.cv))، \(s.swingWord)")
        }
    }

    private func line(_ name: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.ink)
            Spacer(minLength: 2)
            Text(value).font(Theme.sans(16, .bold, relativeTo: .callout)).foregroundStyle(Theme.ink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// 3, 6, 12 or 24 hours of the chart.
struct HoursPicker: View {
    @Binding var hours: Int
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ChartHours.allCases) { h in
                let isOn = h.rawValue == hours
                Button { UISelectionFeedbackGenerator().selectionChanged(); withAnimation(.snappy(duration: 0.25)) { hours = h.rawValue } } label: {
                    Text(h.label)
                        .font(Theme.sans(15, isOn ? .bold : .medium, relativeTo: .subheadline))
                        .foregroundStyle(isOn ? Theme.ink : Theme.soft)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background { if isOn { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card).shadow(color: .black.opacity(0.08), radius: 2, y: 1).matchedGeometryEffect(id: "pill", in: pill) } }
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("آخر \(h.label)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .background(Theme.line.opacity(0.6), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// The finding that matters most right now, with the way to the others.
struct FindingCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let i = model.report?.insights.first {
            Button { model.tab = .insights } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: i.tone == .attention ? "exclamationmark.circle.fill" : i.tone == .good ? "checkmark.circle.fill" : "info.circle.fill")
                        .font(.system(size: 20)).foregroundStyle(i.tone == .attention ? Theme.low : i.tone == .good ? Theme.land : Theme.dose).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(i.title).font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                        Text(i.detail).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
                        Text("بقية التحليل").font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.dose).padding(.top, 2)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .card()
            }
            .buttonStyle(.plain)
        }
    }
}

/// One sentence that says what the numbers mean for the next hour.
struct Outlook: View {
    @EnvironmentObject private var model: AppModel
    var reading: GlucoseReading?
    var now: Date

    var body: some View {
        let said = Self.words(reading: reading, forecast: model.forecast, threshold: model.threshold, status: model.status, known: model.sensorKnown, last: model.latest, now: now)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: said.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(said.color).frame(width: 22, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(said.title).font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                Text(said.detail).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if reading == nil, model.sensorKnown, model.status != .searching {
                    Button("ركّبت حساساً جديداً؟ ابحث عنه") { model.findNewSensor() }
                        .font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.dose).frame(minHeight: 40)
                }
            }
            Spacer(minLength: 0)
            if reading != nil, let p = model.nightRisk(at: now) {
                VStack(alignment: .trailing, spacing: 2) {
                    Label(Say.percent(p), systemImage: "moon.zzz.fill").font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(p >= NightCheck.limit ? Theme.low : Theme.ink)
                    Text("هبوط قبل 8 ص").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }
        .frame(minHeight: 48)
    }

    struct Words: Equatable { var icon: String; var color: Color; var title: String; var detail: String }

    static func words(reading: GlucoseReading?, forecast: Forecast?, threshold: Double, status: SensorLink.Status, known: Bool, last: GlucoseReading?, now: Date) -> Words {
        guard let reading else {
            let was = last.map { "آخر قراءة \($0.display) \(Say.ago($0.date, now: now))." } ?? ""
            switch status {
            case .searching: return .init(icon: "magnifyingglass", color: Theme.soft, title: "أبحث عن الحساس", detail: "أبقِ تطبيق Dexcom يعمل والبلوتوث مفتوحاً. تصل أول قراءة عادةً خلال 5 إلى 10 دقائق.")
            case .warmingUp: return .init(icon: "hourglass", color: Theme.soft, title: "الحساس في فترة الإحماء", detail: "لا توجد قراءات موثوقة حتى تنتهي.")
            case .unavailable: return .init(icon: "exclamationmark.triangle", color: Theme.high, title: "الحساس لا يعطي قراءة الآن", detail: was + " افحص بالإصبع إذا احتجت رقماً.")
            case .ended: return .init(icon: "checkmark.circle", color: Theme.soft, title: "انتهى الحساس", detail: "ركّب الجديد من تطبيق Dexcom وسألتقطه بعدها.")
            case .following: return .init(icon: "wifi.exclamationmark", color: Theme.high, title: last == nil ? "بانتظار أول قراءة" : "لم تصل قراءة جديدة", detail: was + " تنبيهات سكري متوقفة حتى يعود الاتصال.")
            }
        }
        if reading.mgdl < 70 {
            return .init(icon: "exclamationmark.triangle.fill", color: Theme.low, title: "تحت 70 الآن", detail: "خذ سكراً سريعاً حسب خطتك، ثم راقب الرقم بعد 15 دقيقة.")
        }
        guard let f = forecast else { return .init(icon: "hourglass", color: Theme.soft, title: "أجمع القراءات", detail: "يبدأ التوقع بعد قراءات قليلة.") }
        let half = Int(f.middle[5].rounded()), hour = Int(f.middle[11].rounded())
        if f.lowHour >= threshold {
            let when = f.minutesToLow.map { "المتوقع تحت 70 بعد \(Say.duration(minutes: $0)) تقريباً." } ?? "المتوقع بعد نصف ساعة \(half)."
            return .init(icon: "arrow.down.circle.fill", color: Theme.low, title: "احتمال هبوط خلال ساعة: \(Say.percent(f.lowHour))", detail: when)
        }
        if hour > 180, hour > reading.mgdl + 10 {
            return .init(icon: "arrow.up.circle", color: Theme.high, title: "متجه إلى الارتفاع", detail: "المتوقع \(half) بعد نصف ساعة و\(hour) بعد ساعة.")
        }
        return .init(icon: "checkmark.circle", color: Theme.land, title: f.lowHour < 0.1 ? "لا يُتوقع هبوط خلال ساعة" : "احتمال الهبوط خلال ساعة ضعيف", detail: "المتوقع \(half) بعد نصف ساعة و\(hour) بعد ساعة.")
    }
}
