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

    private func said(_ text: String) -> some View {
        Text(verbatim: text).font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink).lineLimit(1).contentTransition(.numericText()).frame(maxWidth: .infinity)
    }

    private func step(_ symbol: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button { UISelectionFeedbackGenerator().selectionChanged(); act() } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.dose)
                .frame(width: 50, height: 50).background(Theme.dose.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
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
