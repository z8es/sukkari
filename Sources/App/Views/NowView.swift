import SwiftUI

struct NowView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showsSettings = false

    var body: some View {
        // Ticks on its own, so the age and the stale check stay right with no new reading.
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let now = context.date, reading = model.liveReading(at: now)
            GeometryReader { space in
                let tight = space.size.height < 640
                VStack(spacing: tight ? 8 : 12) {
                    header(reading, now: now)
                    if model.isMuted { muted }
                    hero(reading, tight: tight)
                    Outlook(reading: reading, now: now)
                    ProfileChart(readings: model.recent, forecast: reading == nil ? nil : model.forecast, doses: model.doses, doseMinutes: model.settings.rules.doseMinutes, now: now)
                        .frame(maxHeight: .infinity)
                    DoseCard(now: now)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(isPresented: $showsSettings) { SettingsView() }
        #if DEBUG
        .task { if Demo.has("settings") { showsSettings = true } }
        #endif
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
        .frame(height: 44)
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
        HStack(alignment: .center, spacing: 14) {
            Text(reading?.display ?? "---")
                .font(Theme.number(tight ? 84 : 104))
                .foregroundStyle(reading == nil ? Theme.soft : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(reading?.mgdl ?? 0)))
                .animation(.snappy, value: reading?.mgdl)
                .frame(height: tight ? 84 : 100)
            VStack(alignment: .leading, spacing: 4) {
                TrendArrow(trend: reading == nil ? nil : Trend(rate: model.rate), size: 34, color: Theme.tint(reading?.zone))
                Text(reading == nil ? " " : Trend(rate: model.rate)?.label ?? "بلا اتجاه بعد")
                    .font(Theme.sans(17, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: "mg/dL").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.map { "السكر \($0.display)، \(Trend(rate: model.rate)?.label ?? "")" } ?? "لا توجد قراءة حالية")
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
