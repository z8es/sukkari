import SwiftUI

/// A quick correction right beside the dose: one unit more or less, a minute earlier or later, or away with it.
/// The arrows point the way the dose moves on the chart. Touching the clock brings a wheel for a time further off.
struct DoseBubble: View {
    @Binding var dose: Dose
    var delete: () -> Void
    @State private var hasWheel = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                step("minus", "وحدة أقل") { dose.units = DosePad.clamp(dose.units - 1) }
                said(Say.units(dose.units, subject: true))
                step("plus", "وحدة أكثر") { dose.units = DosePad.clamp(dose.units + 1) }
            }
            HStack(spacing: 0) {
                step("chevron.right", "بعدها بدقيقة") { dose.date = min(dose.date.addingTimeInterval(60), Date()) }
                Button { withAnimation(.snappy) { hasWheel.toggle() } } label: { said(Say.clock(dose.date)).frame(minHeight: 50).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("غيّر الوقت، \(Say.clock(dose.date))")
                step("chevron.left", "قبلها بدقيقة") { dose.date = dose.date.addingTimeInterval(-60) }
            }
            if hasWheel {
                DatePicker("الوقت", selection: $dose.date, in: ...Date(), displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(height: 120).clipped()
            }
            Button(action: delete) {
                Text("احذفها").font(Theme.sans(17, .medium)).foregroundStyle(Theme.low).frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 252)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(Theme.card)
        .app()
    }

    private func said(_ text: String) -> some View { BubbleWords(text: text) }
    private func step(_ symbol: String, _ label: String, _ act: @escaping () -> Void) -> some View { BubbleStep(symbol: symbol, label: label, act: act) }
}

struct BubbleWords: View {
    var text: String
    var body: some View { Text(verbatim: text).font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8).contentTransition(.numericText()).frame(maxWidth: .infinity) }
}

struct BubbleStep: View {
    var symbol: String
    var label: String
    var act: () -> Void
    var body: some View {
        Button { UISelectionFeedbackGenerator().selectionChanged(); act() } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.dose)
                .frame(width: 50, height: 50).background(Theme.dose.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// The same bubble for a meal: its picture and name, the carbohydrate, and when it was eaten.
struct MealBubble: View {
    @Binding var meal: Meal
    var delete: () -> Void
    @State private var hasWheel = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if let i = MealPhotos.image(meal.id) { Image(uiImage: i).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) } else { MealFlag(size: 34, isFast: meal.isFast) }
                VStack(alignment: .leading, spacing: 2) {
                    TextField("الوجبة", text: $meal.name).font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink).submitLabel(.done)
                    if meal.isFatty { Text("دهنية").font(Theme.sans(14)).foregroundStyle(Theme.high) }
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 4)
            HStack(spacing: 0) {
                BubbleStep(symbol: "minus", label: "كارب أقل") { meal.carbs = max(0, meal.carbs - 5) }
                BubbleWords(text: "\(meal.carbs) غ كارب")
                BubbleStep(symbol: "plus", label: "كارب أكثر") { meal.carbs = min(300, meal.carbs + 5) }
            }
            HStack(spacing: 0) {
                BubbleStep(symbol: "chevron.right", label: "بعدها بدقيقة") { meal.date = min(meal.date.addingTimeInterval(60), Date()) }
                Button { withAnimation(.snappy) { hasWheel.toggle() } } label: { BubbleWords(text: Say.clock(meal.date)).frame(minHeight: 50).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("غيّر وقت الأكل، \(Say.clock(meal.date))")
                BubbleStep(symbol: "chevron.left", label: "قبلها بدقيقة") { meal.date = meal.date.addingTimeInterval(-60) }
            }
            if hasWheel { DatePicker("وقت الأكل", selection: $meal.date, in: ...Date(), displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(height: 120).clipped() }
            Button(action: delete) { Text("احذفها").font(Theme.sans(17, .medium)).foregroundStyle(Theme.low).frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle()) }.buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 264)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(Theme.card)
        .app()
    }
}

/// Corrects or deletes one dose.
struct DoseEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var dose: Dose
    @State private var asks = false
    @State private var isTurning = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("تعديل الجرعة").font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink)
                DoseDial(units: $dose.units, isTurning: $isTurning).frame(width: 150, height: 150)
                DatePicker("الوقت", selection: $dose.date, in: Date().addingTimeInterval(-92 * 86400)...Date()).datePickerStyle(.wheel).labelsHidden().frame(height: 160).clipped()
                Button { model.change(dose); dismiss() } label: { Text("احفظ التعديل").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 56) }.buttonStyle(Solid(color: Theme.dose))
                Button { asks = true } label: { Text("احذف الجرعة").font(Theme.sans(17, .medium)).foregroundStyle(Theme.low).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
            .padding(24)
        }
        .scrollDisabled(isTurning)
        .confirmationDialog("تحذف جرعة \(Say.units(dose.units))؟", isPresented: $asks, titleVisibility: .visible) {
            Button("احذفها", role: .destructive) { model.remove(dose.id); dismiss() }
            Button("أبقها", role: .cancel) {}
        }
        .presentationDetents([.height(620), .large])
        .presentationBackground(Theme.paper)
        .app()
    }
}
