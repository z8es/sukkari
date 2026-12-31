import SwiftUI

/// In the analysis: a better ratio when there is one, and what followed each meal.
struct MealsSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var showsAll = false

    var body: some View {
        let after = Dictionary(model.mealResults.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 12) {
            Title("وجباتك")
            if let a = model.advice { advice(a) }
            if !model.meals.contains(where: { !$0.isFast }) {
                Text("صوّر وجبتك من الشاشة الأولى، ويظهر هنا ما فعلته بسكرك.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            }
            ForEach(model.meals.filter { !$0.isFast }.reversed().prefix(showsAll ? 60 : 5)) { line($0, after[$0.id]) }
            if model.meals.count > 5 { Button(showsAll ? "أقل" : "كل الوجبات") { withAnimation { showsAll.toggle() } }.font(Theme.sans(15, .bold)).foregroundStyle(Theme.dose).frame(minHeight: 40) }
        }
    }

    private func advice(_ a: RatioAdvice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("جرّب معامل \(a.time?.label ?? "وجباتك"): \(Say.decimal(a.new)) بدل \(Say.decimal(a.old))").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink)
            Text("طلعت لك وحدة لكل \(Say.decimal(a.new)) غ تقريباً، من \(a.meals) وجبات بلا جرعات حولها.").font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
            Button { withAnimation { model.accept(a) } } label: { Text("اعتمد \(Say.decimal(a.new))").font(Theme.sans(17, .bold)).frame(maxWidth: .infinity, minHeight: 50) }.buttonStyle(Solid(color: Theme.dose))
        }
        .card()
    }

    private func line(_ m: Meal, _ r: MealResult?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let i = MealPhotos.image(m.id) { Image(uiImage: i).resizable().scaledToFill().frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
                Text(Say.line(Say.day(m.date) + "،", Say.clock(m.date) + "، \(m.carbs) غ" + (r.map { $0.units > 0 ? "، " + Say.units($0.units, subject: true) : "" } ?? ""))).font(Theme.sans(14)).foregroundStyle(Theme.soft)
                if let r { Text("من \(r.start) إلى قمة \(r.peak)، وبعد 4 ساعات \(r.end)" + (r.roseLate ? "، وارتفع متأخراً" : "") + (r.wentLow ? "، ونزل تحت 70" : "")).font(Theme.sans(14)).foregroundStyle(r.wentLow ? Theme.low : Theme.soft) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Menu { Button("احذف الوجبة", role: .destructive) { model.delete(meal: m.id) } } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.soft).frame(width: 44, height: 40) }.accessibilityLabel("خيارات \(m.name)")
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.7) }
    }
}

struct ActivitySection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Title("نشاطك")
            if !model.settings.health {
                Text("اربط تطبيق صحة ليعرف سكري خطواتك وأثرها على سكرك.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
                Button("اربط تطبيق صحة") { model.connectHealth() }.font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose).frame(minHeight: 44)
            } else if model.activity.hours.isEmpty {
                Text("لا توجد خطوات بعد. تأكد من السماح بها في تطبيق صحة.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
            } else {
                let days = model.activity.days(Date()).values
                HStack(spacing: 26) {
                    figure("خطوات اليوم", model.activity.today(Date()))
                    if !days.isEmpty { figure("متوسطك في اليوم", days.reduce(0, +) / days.count) }
                }
                ForEach(model.activityFindings) { i in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(i.title).font(Theme.sans(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                        Text(i.detail).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if model.activityFindings.isEmpty { Text("لم يظهر فرق واضح بعد بين المشي وعدمه.").font(Theme.sans(15)).foregroundStyle(Theme.soft) }
            }
        }
    }

    private func figure(_ name: String, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(n)").font(Theme.sans(22, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
            Text(name).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
        }
    }
}
