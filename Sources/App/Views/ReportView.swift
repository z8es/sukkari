import Charts
import SwiftUI

/// The report Clarity prints, from what this phone holds: one page, any of four stretches, and a PDF of it.
struct Report: Equatable {
    var span: Span
    var stats: Stats
    var before: Stats
    var bands: [DayBand]
    var days: [(date: Date, line: [GlucoseReading], stats: Stats)]
    var units: Double?
    var shots: Double?
    var carbs: Double?
    var from: Date
    var to: Date

    static func == (a: Report, b: Report) -> Bool { a.span == b.span && a.to == b.to }

    static func make(span: Span, readings: [GlucoseReading], tally: DoseTally, meals: [Meal], now: Date, calendar: Calendar = .current) -> Report {
        let from = span.start(now), length = now.timeIntervalSince(from)
        let now30 = readings.filter { $0.date >= from }, old = readings.filter { $0.date >= from.addingTimeInterval(-length) && $0.date < from }
        let days = Dictionary(grouping: now30) { calendar.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }.prefix(14).map { (date: $0.key, line: $0.value, stats: Stats($0.value)) }
        let eaten = Dictionary(grouping: meals.filter { $0.date >= from }) { calendar.startOfDay(for: $0.date) }.values.map { $0.reduce(0) { $0 + $1.carbs } }
        let average = tally.average(span)
        return Report(span: span, stats: Stats(now30), before: Stats(old), bands: DayBand.typicalDay(now30, calendar: calendar), days: Array(days), units: average?.units, shots: average?.shots,
                      carbs: eaten.isEmpty ? nil : Double(eaten.reduce(0, +)) / Double(eaten.count), from: from, to: now)
    }
}

struct ReportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var span = Span.fortnight
    @State private var report: Report?
    @State private var file: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Picker("المدة", selection: $span) { ForEach([Span.week, .fortnight, .month, .quarter]) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                    if let report { ReportPage(report: report) }
                }
                .padding(20)
            }
            .sheetStyle("التقرير") { dismiss() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { if let file { ShareLink(item: file) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("شارك PDF") } } }
        }
        .task(id: span) {
            file = nil
            let now = Date(), all = (try? model.database.readings(from: now.addingTimeInterval(-Double(span.rawValue) * 2 * 86400))) ?? []
            let r = Report.make(span: span, readings: all, tally: model.tally, meals: model.meals, now: now)
            report = r
            file = Self.pdf(r)
        }
    }

    @MainActor static func pdf(_ r: Report) -> URL? {
        let page = ReportPage(report: r).padding(32).frame(width: 560).background(Theme.paper).app()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sukkari-report-\(r.span.rawValue).pdf")
        var made = false
        ImageRenderer(content: page).render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let c = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF()
            made = true
        }
        return made ? url : nil
    }
}

struct ReportPage: View {
    var report: Report

    var body: some View {
        let s = report.stats
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Title("آخر \(report.span.label)")
                Text("من \(Say.day(report.from)) إلى \(Say.day(report.to))، والحساس عمل \(min(100, Int((s.days / Double(max(1, report.span.rawValue)) * 100).rounded())))% من الوقت.").font(Theme.sans(14)).foregroundStyle(Theme.soft)
            }
            HStack(alignment: .top, spacing: 0) {
                figure("المتوسط", "\(Int(s.mean.rounded()))", report.before.isEnough ? "كان \(Int(report.before.mean.rounded()))" : nil)
                figure("مؤشر GMI", String(format: "%.1f%%", Stats.gmi(mean: s.mean)), nil)
                figure("الانحراف", "\(Int((s.cv * s.mean).rounded()))", nil)
                figure("التذبذب", Stats.percent(s.cv), report.before.isEnough ? "كان \(Stats.percent(report.before.cv))" : nil)
            }
            VStack(alignment: .leading, spacing: 8) {
                RangeBar(stats: s).frame(height: 28)
                HStack(spacing: 0) {
                    share("تحت 54", s.veryLow); share("54–69", s.low); share("70–180", s.inRange); share("181–250", s.high); share("فوق 250", s.veryHigh)
                }
                if report.before.isEnough { Text("في النطاق \(Stats.percent(s.inRange))، وكان \(Stats.percent(report.before.inRange)) في المدة التي قبلها.").font(Theme.sans(14)).foregroundStyle(Theme.soft) }
            }
            if report.bands.count >= 24 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("اليوم المعتاد").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink)
                    DayChart(bands: report.bands).frame(height: 220)
                }
            }
            if report.units != nil || report.carbs != nil {
                HStack(alignment: .top, spacing: 0) {
                    if let u = report.units { figure("وحدة في اليوم", Say.decimal(u), nil) }
                    if let n = report.shots { figure("إبرة في اليوم", Say.decimal(n), nil) }
                    if let c = report.carbs { figure("غ كارب في اليوم", "\(Int(c.rounded()))", nil) }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("يوماً بيوم").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink)
                ForEach(report.days, id: \.date) { d in
                    HStack(spacing: 12) {
                        Text(Say.day(d.date)).font(Theme.sans(13)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8).frame(width: 84, alignment: .leading)
                        DayTrace(day: d.date, line: d.line).frame(height: 40)
                        VStack(alignment: .trailing, spacing: 0) { Text("\(Int(d.stats.mean.rounded()))").font(Theme.sans(15, .bold)).foregroundStyle(Theme.ink); Text(Stats.percent(d.stats.inRange)).font(Theme.sans(12)).foregroundStyle(Theme.soft) }.frame(width: 40, alignment: .trailing)
                    }
                }
                Text("الرقم الأول متوسط اليوم، وتحته وقته في النطاق.").font(Theme.sans(12)).foregroundStyle(Theme.soft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func figure(_ name: String, _ value: String, _ was: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(Theme.sans(23, .bold)).foregroundStyle(Theme.ink)
            Text(name).font(Theme.sans(13)).foregroundStyle(Theme.soft)
            if let was { Text(was).font(Theme.sans(12)).foregroundStyle(Theme.soft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func share(_ name: String, _ x: Double) -> some View {
        VStack(spacing: 1) { Text(Stats.percent(x)).font(Theme.sans(15, .bold)).foregroundStyle(Theme.ink); Text(name).font(Theme.sans(11)).foregroundStyle(Theme.soft) }.frame(maxWidth: .infinity)
    }
}

/// One day as a thin line over the range, midnight to midnight, left to right.
struct DayTrace: View {
    var day: Date
    var line: [GlucoseReading]
    var body: some View {
        Canvas { c, size in
            func y(_ v: Double) -> CGFloat { size.height * CGFloat(1 - (min(max(v, 40), 300) - 40) / 260) }
            c.fill(Path(CGRect(x: 0, y: y(180), width: size.width, height: y(70) - y(180))), with: .color(Theme.land.opacity(0.12)))
            for r in line {
                let x = size.width * CGFloat(r.date.timeIntervalSince(day) / 86400), color = r.mgdl < 70 ? Theme.low : r.mgdl > 180 ? Theme.high : Theme.land
                c.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y(Double(r.mgdl)) - 0.9, width: 1.8, height: 1.8)), with: .color(color))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
