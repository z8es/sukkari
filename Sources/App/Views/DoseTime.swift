import SwiftUI

extension DoseWhen {
    /// "الآن", "قبل 5 دقائق", or the clock.
    var label: String {
        switch self {
        case .ago(0): return "الآن"
        case .ago(let m): return "قبل " + Say.duration(minutes: m)
        case .at(let d): return Say.clock(d)
        }
    }
}

/// When it was taken. The last five minutes are one touch each and close the sheet; the wheel is for anything earlier.
struct DoseTimeSheet: View {
    @Binding var when: DoseWhen
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        VStack(spacing: 20) {
            Text("متى أخذتها؟").font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink)
            MinutesAgo(date: date) { m in when = .ago(m); dismiss() }
            DatePicker("الوقت", selection: $date, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(height: 160).clipped()
            Button { when = .at(date.lastTime(before: Date())); dismiss() } label: {
                Text("اعتمد \(Say.clock(date))").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(Solid(color: Theme.dose))
        }
        .padding(24)
        .onAppear { date = when.date(now: Date()) }
        .presentationDetents([.height(430)])
        .presentationBackground(Theme.paper)
        .app()
    }
}

extension Date {
    /// A time of day with no date means the last time the clock showed it.
    func lastTime(before now: Date, calendar: Calendar = .current) -> Date {
        let c = calendar.dateComponents([.hour, .minute], from: self)
        let today = calendar.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: now) ?? self
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }
}

/// Now, and one to five minutes ago.
struct MinutesAgo: View {
    var date: Date
    var choose: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("قبل كم دقيقة؟").font(Theme.sans(14, relativeTo: .footnote)).foregroundStyle(Theme.soft)
            HStack(spacing: 8) {
                ForEach(0...5, id: \.self) { m in
                    let isOn = Int((Date().timeIntervalSince(date) / 60).rounded()) == m
                    Button { UISelectionFeedbackGenerator().selectionChanged(); choose(m) } label: {
                        Text(verbatim: m == 0 ? "الآن" : "\(m)")
                            .font(Theme.sans(17, .bold)).foregroundStyle(isOn ? .white : Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(isOn ? Theme.dose : Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(m == 0 ? "الآن" : "قبل " + Say.duration(minutes: m))
                }
            }
        }
    }
}

/// A quick correction right beside the dose: one unit more or less, a minute earlier or later, or away with it.
/// The arrows point the way the dose moves on the chart.
struct DoseBubble: View {
    @Binding var dose: Dose
    var delete: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                step("minus", "وحدة أقل") { dose.units = DosePad.clamp(dose.units - 1) }
                said(Say.units(dose.units, subject: true))
                step("plus", "وحدة أكثر") { dose.units = DosePad.clamp(dose.units + 1) }
            }
            HStack(spacing: 0) {
                step("chevron.right", "بعدها بدقيقة") { dose.date = min(dose.date.addingTimeInterval(60), Date()) }
                said(Say.clock(dose.date))
                step("chevron.left", "قبلها بدقيقة") { dose.date = dose.date.addingTimeInterval(-60) }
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
