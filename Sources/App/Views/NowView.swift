import SwiftUI

/// Three things fill the first screen: the number and where it is going, the hours behind it, and the dose. One line of words,
/// a second only when there is something to do. A little below: the swing, and what was taken today. The rest lives in the analysis.
struct NowView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("chartHours") private var hours = ChartHours.three.rawValue
    @State private var showsSettings = false
    /// The page holds still while the wheel turns.
    @State private var isTurning = false
    /// The meal camera stands where the wheel was.
    @State private var hasCamera = false
    @State private var seenPulse = 0

    var body: some View {
        GeometryReader { space in
            let small = space.size.height < 640
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 14) {
                        // Ticks on its own, so the age and the stale check stay right with no new reading.
                        TimelineView(.periodic(from: .now, by: 5)) { context in
                            top(context.date, small: small, chart: min(380, max(small ? 170 : 220, space.size.height - 446)))
                        }
                        // From iOS 26 the tab bar floats and shows what lies behind it: nothing, until the page is scrolled.
                        if #available(iOS 26.0, *) { Color.clear.frame(height: 40) }
                        SwingCard().id(1)
                        DosesCard().id(2)
                    }
                    .padding(.horizontal, 20)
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
        .task { if Demo.has("settings") { showsSettings = true }; if Demo.has("meal") || Demo.has("camera") { hasCamera = true } }
        #endif
        .onChange(of: model.cameraPulse) { seenPulse = model.cameraPulse; withAnimation(.snappy) { hasCamera = true } }
        .onAppear { if model.cameraPulse > seenPulse { seenPulse = model.cameraPulse; hasCamera = true } }
    }

    private func top(_ now: Date, small: Bool, chart: CGFloat) -> some View {
        let reading = model.liveReading(at: now), trend = reading == nil ? nil : Trend(rate: model.rate)
        let said = Outlook.words(reading: reading, trend: trend, forecast: model.forecast, threshold: model.threshold, night: model.nightRisk(at: now),
                                 status: model.status, known: model.sensorKnown, last: model.latest, now: now)
        return VStack(spacing: 14) {
            header(reading, now: now)
            if model.isMuted { muted }
            VStack(spacing: 6) {
                Hero(value: reading?.display ?? "---", trend: trend, zone: reading?.zone, line: said.line, lineColor: said.color, detail: said.detail, size: small ? 92 : 116)
                    .animation(.snappy, value: reading?.mgdl)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([reading.map { "السكر \($0.display)" }, said.line, said.detail].compactMap { $0 }.joined(separator: "، "))
                // Low, or about to be: the one thing to press stands large, until it has been pressed.
                if let r = reading, r.mgdl < 70 || model.lowIsAhead, !model.meals.contains(where: { $0.isFast && now.timeIntervalSince($0.date) < 15 * 60 }) {
                    Button { UINotificationFeedbackGenerator().notificationOccurred(.success); model.takeSugar() } label: {
                        Label("أخذت \(Meal.fastGrams) غ كارب سريع", systemImage: "bolt.fill").font(Theme.sans(19, .bold, relativeTo: .title3)).frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(Solid(color: Theme.low)).padding(.top, 4)
                }
                if reading == nil, model.sensorKnown, model.status != .searching {
                    Button("ركّبت حساساً جديداً؟ ابحث عنه") { model.findNewSensor() }
                        .font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.dose).frame(minHeight: 40)
                }
            }
            // The meal takes the chart's place too, so that its last button is on the screen.
            if !hasCamera {
                ProfileChart(readings: model.recent, forecast: reading == nil ? nil : model.forecast, doses: model.doses, meals: model.meals.filter { $0.date > now.addingTimeInterval(-26 * 3600) }, now: now, span: ChartHours(rawValue: hours) ?? .three)
                    .frame(height: max(150, chart - (said.detail == nil ? 0 : 26) - (reading.map { $0.mgdl < 70 || model.lowIsAhead } ?? false ? 66 : 0)))
                HourTabs(chosen: ChartHours(rawValue: hours) ?? .three) { h in
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.snappy(duration: 0.25)) { hours = h.rawValue }
                }
                .padding(.vertical, -7)
            }
            if hasCamera {
                MealCard(now: now) { withAnimation(.snappy) { hasCamera = false } }
            } else {
                DoseCard(now: now, isTurning: $isTurning) { withAnimation(.snappy) { hasCamera = true } }
            }
        }
    }

    private func header(_ reading: GlucoseReading?, now: Date) -> some View {
        HStack(spacing: 7) {
            if let reading {
                Circle().fill(Theme.land).frame(width: 7, height: 7)
                Text(Say.ago(reading.date, now: now)).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
            }
            Spacer()
            Button { showsSettings = true } label: { Image(systemName: "gearshape").font(.system(size: 19)).foregroundStyle(Theme.soft).frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle()) }
                .accessibilityLabel("الإعدادات")
        }
        .frame(height: 36)
    }

    private var muted: some View {
        Button { model.unmute() } label: {
            HStack(spacing: 10) {
                Image(systemName: "bell.slash.fill")
                Text("التنبيهات متوقفة").lineLimit(1)
                Spacer(minLength: 0)
                Text("شغّلها").underline()
            }
            .font(Theme.sans(15, .bold, relativeTo: .subheadline))
            .foregroundStyle(Theme.low)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.low.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// What the numbers mean for the next hour, in one line; a second one only when there is something to do.
enum Outlook {
    struct Words: Equatable { var line: String; var detail: String?; var color = Theme.ink }

    static func words(reading: GlucoseReading?, trend: Trend?, forecast: Forecast?, threshold: Double, night: Double?, status: SensorLink.Status, known: Bool, last: GlucoseReading?, now: Date) -> Words {
        guard let reading else {
            let was = last.map { "آخر قراءة \($0.display) \(Say.ago($0.date, now: now))." } ?? ""
            switch status {
            case .searching: return .init(line: "أبحث عن الحساس", detail: "أبقِ تطبيق Dexcom يعمل والبلوتوث مفتوحاً. تصل أول قراءة عادةً خلال 5 إلى 10 دقائق.")
            case .warmingUp: return .init(line: "الحساس في فترة الإحماء", detail: "لا توجد قراءات موثوقة حتى تنتهي.")
            case .unavailable: return .init(line: "الحساس لا يعطي قراءة الآن", detail: was + " افحص بالإصبع إذا احتجت رقماً.")
            case .ended: return .init(line: "انتهى الحساس", detail: "ركّب الجديد من تطبيق Dexcom وسألتقطه بعدها.")
            case .following: return .init(line: last == nil ? "بانتظار أول قراءة" : "لم تصل قراءة جديدة", detail: was + " تنبيهات سكري متوقفة حتى يعود الاتصال.")
            }
        }
        if reading.mgdl < 70 { return .init(line: "تحت 70 الآن", detail: "خذ سكراً سريعاً حسب خطتك، ثم راقب الرقم بعد 15 دقيقة.", color: Theme.low) }
        guard let f = forecast else { return .init(line: trend?.label ?? "أجمع القراءات", detail: "يبدأ التوقع بعد قراءات قليلة.") }
        if f.lowHour >= threshold {
            return .init(line: "احتمال هبوط \(Say.percent(f.lowHour)) خلال ساعة",
                         detail: f.minutesToLow.map { "المتوقع تحت 70 بعد \(Say.duration(minutes: $0)) تقريباً." } ?? "المتوقع بعد نصف ساعة \(Int(f.middle[5].rounded())).", color: Theme.low)
        }
        let hour = Int(f.middle[11].rounded())
        if hour > 180, hour > reading.mgdl + 10 { return .init(line: "متجه إلى \(hour) خلال ساعة") }
        if reading.mgdl > 180 { return .init(line: "مرتفع، والمتوقع \(hour) بعد ساعة") }
        if let night, night >= NightCheck.limit { return .init(line: "احتمال هبوط قبل 8 ص: \(Say.percent(night))", color: Theme.low) }
        let way = trend.map { $0.label + "، و" } ?? ""
        return .init(line: way + (f.lowHour < 0.1 ? "لا يُتوقع هبوط" : "احتمال الهبوط ضعيف"))
    }
}

// MARK: Below the first screen

extension Mark {
    var color: Color { self == .good ? Theme.land : self == .close ? Theme.high : Theme.low }
}

/// Green up to 33%, yellow up to the goal of 36%, red above it.
struct SwingCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Swing(items: Span.allCases.map { span in
            let s = model.balance[span] ?? Stats([])
            return .init(id: span.rawValue, name: span.label, value: s.isEnough ? Stats.percent(s.cv) : "--", color: s.isEnough ? s.swingMark.color : Theme.line, word: s.isEnough ? s.swingWord : "")
        })
        .card()
    }
}

/// What was taken today, one line each. Touching a line opens the same bubble as on the chart.
struct DosesCard: View {
    @EnvironmentObject private var model: AppModel
    /// The dose in the open bubble, as it stands there; it is saved when the bubble closes.
    @State private var held: Dose?
    @State private var showsAll = false

    var body: some View {
        let t = model.tally, today = model.doses.filter { Calendar.current.isDateInToday($0.date) }.reversed()
        VStack(alignment: .leading, spacing: 6) {
            Heading(title: "جرعات اليوم", note: t.today.shots == 0 ? nil : "\(Say.units(t.today.units, subject: true)) في \(Say.shots(t.today.shots))")
            ForEach(Array(today)) { d in
                let shown = held?.id == d.id ? held! : d
                Button { held = d } label: {
                    TimelineView(.everyMinute) { context in
                        let left = shown.date.addingTimeInterval(Double(model.settings.rules.doseMinutes) * 60).timeIntervalSince(context.date)
                        DoseLine(units: shown.units, time: Say.clock(shown.date), left: left > 0 ? "باقي " + Say.left(left) : nil)
                    }
                }
                    .buttonStyle(.plain)
                    .accessibilityLabel("عدّل جرعة \(Say.clock(d.date))")
                    .popover(isPresented: Binding(get: { held?.id == d.id }, set: { if !$0 { close() } })) {
                        DoseBubble(dose: Binding(get: { held ?? d }, set: { held = $0 })) { held = nil; model.remove(d.id) }
                    }
            }
            HStack(spacing: 8) {
                Text(t.average(.fortnight).map { "متوسطك \(Say.decimal($0.units)) وحدة و\(Say.decimal($0.shots)) إبرة في اليوم." } ?? (t.today.shots == 0 ? "لا جرعات مسجلة اليوم." : ""))
                    .foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button("السجل") { showsAll = true }.foregroundStyle(Theme.dose).frame(minHeight: 36)
            }
            .font(Theme.sans(14, relativeTo: .subheadline))
        }
        .card()
        .sheet(isPresented: $showsAll) { DoseLog() }
    }

    private func close() {
        if let held, let was = model.doses.first(where: { $0.id == held.id }), was != held { model.change(held) }
        held = nil
    }
}

extension View {
    /// The plate that holds one subject. No border: the paper around it is a shade darker.
    func card() -> some View {
        padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}
