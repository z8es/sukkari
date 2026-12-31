import SwiftUI
import Charts

struct InsightsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var period = 14
    @State private var addsLab = false
    @State private var showsDoses = false
    @State private var showsReport = false
    @State private var explains = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    if let r = model.report {
                        VStack(alignment: .leading, spacing: 34) {
                            a1c(r)
                            range(r).id(1)
                            findings(r).id(2)
                            LowsSection().id(9)
                            MealsSection().id(7)
                            typicalDay(r).id(3)
                            ActivitySection().id(8)
                            DoseTrends(tally: model.tally).id(6)
                            AfterDose(outcomes: r.outcomes).id(4)
                            accuracy.id(5)
                            ExpectedSection().id(10)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                    } else {
                        empty
                    }
                }
                #if DEBUG
                .task { if let n = Demo.section { try? await Task.sleep(for: .seconds(4)); scroll.scrollTo(n, anchor: .top) } }
                #endif
            }
            .background(Theme.paper.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .principal) { Text("التحليل").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink) }
                ToolbarItem(placement: .topBarLeading) {
                    Button { showsReport = true } label: { Image(systemName: "doc.text").foregroundStyle(Theme.ink) }.accessibilityLabel("التقرير")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsDoses = true } label: { Image(systemName: "list.bullet").foregroundStyle(Theme.ink) }.accessibilityLabel("سجل الجرعات")
                }
            }
            .toolbarBackground(Theme.paper, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { model.analyse() }
        }
        .onAppear { model.analyse() }
        .sheet(isPresented: $addsLab) { LabSheet() }
        .sheet(isPresented: $showsDoses) { DoseLog() }
        .sheet(isPresented: $showsReport) { ReportView() }
        #if DEBUG
        .task { if Demo.has("report") { showsReport = true } }
        #endif
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "chart.xyaxis.line").font(.system(size: 40)).foregroundStyle(Theme.soft)
            Text("لا يوجد تاريخ كافٍ بعد").font(Theme.sans(20, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
            Text("استورد قراءاتك السابقة من الإعدادات ليبدأ التحليل اليوم، أو انتظر أسبوعاً من القراءات.").font(Theme.sans(16)).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
        }
        .padding(40)
        .frame(maxWidth: .infinity, minHeight: 460)
    }

    // MARK: Expected A1c

    private func a1c(_ r: InsightReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Title("التراكمي المتوقع")
            if let a = r.a1c, a.ready {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.1f", a.value)).font(Theme.number(72)).foregroundStyle(Theme.ink)
                    Text("%").font(Theme.number(32)).foregroundStyle(Theme.soft)
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(height: 72)
                HStack(spacing: 26) {
                    figure("متوسطك", "\(Int(a.average.rounded()))")
                    figure("مؤشر GMI في Clarity", String(format: "%.1f%%", a.gmi))
                }
                .padding(.vertical, 6)
                Text(a.labs > 0
                     ? "من \(Say.days(Int(a.days))) من القراءات، ومعدّل على \(a.labs == 1 ? "نتيجة مختبر واحدة لك" : "\(a.labs) من نتائج مختبرك"). الحساس وحده يعطي \(String(format: "%.1f", a.sensorOnly))%."
                     : "تقدير من \(Say.days(Int(a.days)))، وقد يختلف المختبر بنحو نصف درجة. أضف آخر نتيجة مختبر ليصبح أقرب إليك.")
                    .font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("يحتاج 14 يوماً من القراءات. لديك الآن \(Say.days(Int(r.a1c?.days ?? r.historyDays))).").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            }
            Button { addsLab = true } label: { Label("نتائج المختبر", systemImage: "plus").font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.dose).frame(minHeight: 44) }
        }
    }

    // MARK: Time in each range

    private func range(_ r: InsightReport) -> some View {
        let s = r.periods[period] ?? Stats([])
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Title("الوقت في كل نطاق")
                Spacer()
                Picker("", selection: $period) { ForEach([14, 30, 90], id: \.self) { Text("\($0) يوماً").tag($0) } }.pickerStyle(.menu).tint(Theme.dose)
            }
            RangeBar(stats: s).frame(height: 30)
            VStack(spacing: 0) {
                row("فوق 250", s.veryHigh, "أقل من 5%", Theme.high)
                row("181 إلى 250", s.high, nil, Theme.high.opacity(0.6))
                row("70 إلى 180", s.inRange, "أكثر من 70%", Theme.land)
                row("54 إلى 69", s.low, nil, Theme.low.opacity(0.6))
                row("تحت 54", s.veryLow, "أقل من 1%", Theme.low)
            }
            HStack(spacing: 26) {
                figure("المتوسط", "\(Int(s.mean.rounded()))")
                figure("التذبذب", "\(Int((s.cv * 100).rounded()))%")
                figure("كل ما تحت 70", String(format: "%.1f%%", s.below * 100), flag: s.below >= 0.04)
            }
        }
    }

    private func row(_ name: String, _ share: Double, _ goal: String?, _ color: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4).fill(color).frame(width: 14, height: 14)
            Text(name).foregroundStyle(Theme.ink)
            Spacer()
            if let goal { Text("الهدف \(goal)").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft) }
            Text(share > 0 && share < 0.01 ? "<1%" : "\(Int((share * 100).rounded()))%").font(Theme.sans(16, .bold)).foregroundStyle(Theme.ink).frame(width: 52, alignment: .trailing)
        }
        .font(Theme.sans(16))
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.7) }
    }

    private func figure(_ name: String, _ value: String, flag: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.sans(22, .bold, relativeTo: .title3)).foregroundStyle(flag ? Theme.low : Theme.ink)
            Text(name).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
        }
    }

    // MARK: Findings

    private func findings(_ r: InsightReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Title("ما وجدته في بياناتك")
            if r.insights.isEmpty {
                Text("تظهر الملاحظات بعد أسبوع من القراءات على الأقل.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            }
            ForEach(r.insights) { i in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: i.tone == .attention ? "exclamationmark.circle.fill" : i.tone == .good ? "checkmark.circle.fill" : "info.circle.fill")
                        .font(.system(size: 19)).foregroundStyle(i.tone == .attention ? Theme.low : i.tone == .good ? Theme.land : Theme.dose).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(i.title).font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                        Text(i.detail).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("ملاحظات من قراءاتك وليست تشخيصاً.").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
        }
    }

    // MARK: Typical day

    private func typicalDay(_ r: InsightReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Title("يومك المعتاد")
            if r.day.count < 24 {
                Text("يكتمل بعد أسبوع من القراءات.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            } else {
                DayChart(bands: r.day).frame(height: 246)
                Text("الخط هو الوسط في آخر 30 يوماً. الشريط الغامق نصف أيامك، والفاتح 9 من كل 10.").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
            }
        }
    }

    // MARK: How good the early warning is

    private var accuracy: some View {
        VStack(alignment: .leading, spacing: 8) {
            Title("دقة التنبيه المبكر عندك")
            if let p = model.personal, p.report.testDays >= 1 {
                let q = p.report
                if q.lows > 0 {
                    Text("سبق \(q.warned) من \(Say.lows(q.lows))، بفارق \(Say.duration(minutes: q.medianLead)) في الوسط.").font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                } else {
                    Text("لا هبوط في أيام الاختبار.").font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                }
                Text("جُرّب على آخر \(Say.days(max(1, Int(q.testDays.rounded())))) لم يتعلم منها، مع \(String(format: "%.1f", q.extraPerDay)) تنبيه زائد في اليوم. خطأ التوقع بعد نصف ساعة \(Int(q.missAfter.rounded())) وكان \(Int(q.missBefore.rounded())) قبل أن يتعلم منك.")
                    .font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(model.isLearning ? "يتعلم من قراءاتك الآن." : "يعمل الآن بالنموذج العام، ويبدأ التعلم منك بعد يومين من القراءات.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            }
        }
    }
}

struct Title: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(Theme.sans(22, .bold, relativeTo: .title2)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
}

/// Low first, high last, in the order the words beside it are read.
struct RangeBar: View {
    var stats: Stats
    var body: some View {
        GeometryReader { g in
            let parts: [(Double, Color)] = [(stats.veryLow, Theme.low), (stats.low, Theme.low.opacity(0.6)), (stats.inRange, Theme.land), (stats.high, Theme.high.opacity(0.6)), (stats.veryHigh, Theme.high)].filter { $0.0 > 0.0005 }
            let room = g.size.width - CGFloat(max(0, parts.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { i in
                    Rectangle().fill(parts[i].1).frame(width: max(3, room * parts[i].0))
                }
            }
            .frame(width: g.size.width, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .accessibilityHidden(true)
    }
}

struct DayChart: View {
    var bands: [DayBand]
    @State private var at: Int?

    var body: some View {
        let points = bands + (bands.first.map { [DayBand(minute: 1440, p5: $0.p5, p25: $0.p25, p50: $0.p50, p75: $0.p75, p95: $0.p95)] } ?? [])
        let top = min(400, max(220, (bands.map(\.p95).max() ?? 0) + 15))
        Chart {
            ForEach(points) { b in
                AreaMark(x: .value("الساعة", b.minute), yStart: .value("", max(40, b.p5)), yEnd: .value("", min(top, b.p95)), series: .value("s", "wide")).foregroundStyle(Theme.dose.opacity(0.13)).interpolationMethod(.monotone)
            }
            ForEach(points) { b in
                AreaMark(x: .value("الساعة", b.minute), yStart: .value("", b.p25), yEnd: .value("", b.p75), series: .value("s", "half")).foregroundStyle(Theme.dose.opacity(0.28)).interpolationMethod(.monotone)
            }
            ForEach(points) { b in
                LineMark(x: .value("الساعة", b.minute), y: .value("الوسط", b.p50), series: .value("s", "middle")).foregroundStyle(Theme.ink).lineStyle(.init(lineWidth: 2.4)).interpolationMethod(.monotone)
            }
            if let at, let b = bands.min(by: { abs($0.minute - at) < abs($1.minute - at) }) {
                RuleMark(x: .value("", b.minute)).foregroundStyle(Theme.soft.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Say.clock(minute: b.minute)).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
                            Text("الوسط \(Int(b.p50))").font(Theme.sans(15, .bold)).foregroundStyle(Theme.ink)
                            Text("من \(Int(b.p5)) إلى \(Int(b.p95))").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
                        }
                        .environment(\.layoutDirection, .rightToLeft)
                        .padding(8).background(Theme.card, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                    }
            }
        }
        .chartXScale(domain: 0...1440)
        .chartYScale(domain: 40...top)
        .chartXSelection(value: $at)
        .measured(Tick.minutes(1440, ChartHours.day.ruler) { Say.clock(minute: $0) })
    }
}

extension View {
    /// The app's own axes around one of the system's charts: the range behind it, its two numbers beside it, the ruler under it and
    /// a thin line up from each number. The chart itself says where they belong.
    func measured(_ ticks: [Tick]) -> some View {
        chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartBackground { proxy in
                GeometryReader { g in
                    if let plot = proxy.plotFrame.map({ g[$0] }), let high = proxy.position(forY: 180.0), let low = proxy.position(forY: 70.0) {
                        ZStack(alignment: .topLeading) {
                            Limits(high: high, low: low, width: plot.width)
                            Path { path in
                                for t in ticks where t.size == .long {
                                    let x = Ruler.sharp(t.at, plot.width)
                                    path.move(to: CGPoint(x: x, y: 0))
                                    path.addLine(to: CGPoint(x: x, y: plot.height))
                                }
                            }
                            .stroke(Theme.ink.opacity(0.1), style: StrokeStyle(lineWidth: 1))
                            Ruler(ticks: ticks, width: plot.width).offset(y: plot.height)
                        }
                        .offset(x: plot.minX, y: plot.minY)
                    }
                }
            }
            .padding(.leading, 12) // half of the first number stands left of its line
            .padding(.trailing, Limits.side)
            .padding(.bottom, Ruler.height)
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// The usual curve after a dose: what the meal and the insulin do together.
struct AfterDose: View {
    var outcomes: [DoseOutcome]
    @State private var time: MealTime?

    private struct Step: Identifiable { var id: Int; var low: Double; var mid: Double; var high: Double }

    var body: some View {
        let big = outcomes.filter { $0.dose.units >= 4 }
        let counts = Dictionary(grouping: big, by: \.time).mapValues(\.count)
        let chosen = time == nil ? big : big.filter { $0.time == time }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Title("بعد جرعاتك")
                Spacer()
                Picker("", selection: $time) {
                    Text("كل الأوقات").tag(MealTime?.none)
                    ForEach(MealTime.allCases.filter { (counts[$0] ?? 0) >= 5 }) { Text($0.label).tag(MealTime?.some($0)) }
                }
                .pickerStyle(.menu).tint(Theme.dose)
            }
            if chosen.count < 5 {
                Text("يظهر المنحنى بعد 5 جرعات من 4 وحدات أو أكثر.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            } else {
                let steps = self.steps(chosen)
                Chart {
                    ForEach(steps) { s in AreaMark(x: .value("دقيقة", s.id), yStart: .value("", s.low), yEnd: .value("", s.high)).foregroundStyle(Theme.dose.opacity(0.24)).interpolationMethod(.monotone) }
                    ForEach(steps) { s in LineMark(x: .value("دقيقة", s.id), y: .value("الوسط", s.mid)).foregroundStyle(Theme.ink).lineStyle(.init(lineWidth: 2.4)).interpolationMethod(.monotone) }
                }
                .chartXScale(domain: 0...240)
                .chartYScale(domain: 40...max(210, (steps.map(\.high).max() ?? 0) + 15))
                .measured(Tick.minutes(240, .init(short: 30, long: 60)) { ["الجرعة", "ساعة", "ساعتان", "3 ساعات", "4 ساعات"][$0 / 60] })
                .frame(height: 226)
                Text("\(Say.doses(chosen.count)) من 4 وحدات أو أكثر. القمة في الوسط \(Int(quantile(chosen.map(\.peak), 0.5))) بعد \(Say.duration(minutes: Int(quantile(chosen.map { Double($0.minutesToPeak) }, 0.5))))، ونزل تحت 70 بعد \(Int((100 * Double(chosen.filter(\.wentLow).count) / Double(chosen.count)).rounded()))% منها.")
                    .font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func steps(_ o: [DoseOutcome]) -> [Step] {
        (0..<DoseOutcome.points).compactMap { i in
            let v = o.compactMap { $0.curve[i] }
            guard v.count >= 4 else { return nil }
            return Step(id: i * DoseOutcome.step, low: quantile(v, 0.25), mid: quantile(v, 0.5), high: quantile(v, 0.75))
        }
    }
}
