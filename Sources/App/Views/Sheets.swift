import SwiftUI

/// Lab results, which teach the expected A1c this person's own difference from the formula.
struct LabSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var value = 6.0
    @State private var date = Date()
    @State private var labs: [Database.Lab] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("النتيجة", selection: $value) { ForEach(40...140, id: \.self) { Text(String(format: "%.1f%%", Double($0) / 10)).tag(Double($0) / 10) } }
                        .pickerStyle(.wheel).frame(height: 130)
                    DatePicker("تاريخ التحليل", selection: $date, in: ...Date(), displayedComponents: .date)
                    Button("أضف النتيجة") {
                        model.add(.init(date: Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date).map { min($0, Date()) } ?? date, a1c: value))
                        reload()
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    .font(Theme.sans(17, .bold))
                } footer: {
                    Text("كل نتيجة تقرّب التقدير من مختبرك، لأن الفرق بين الحساس والمختبر يختلف من شخص لآخر.")
                }
                if !labs.isEmpty {
                    Section("نتائجك") {
                        ForEach(labs) { l in HStack { Text(Say.day(l.date)); Spacer(); Text(String(format: "%.1f%%", l.a1c)).font(Theme.sans(17, .bold)) } }
                            .onDelete { $0.map { labs[$0] }.forEach(model.delete(lab:)); reload() }
                    }
                }
            }
            .sheetStyle("نتائج المختبر") { dismiss() }
        }
        .onAppear(perform: reload)
    }

    private func reload() { labs = (try? model.database.labs()) ?? [] }
}

/// Every logged dose. Tap to correct, swipe to delete.
struct DoseLog: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var doses: [Dose] = []
    @State private var editing: Dose?

    var body: some View {
        NavigationStack {
            List {
                let days = Dictionary(grouping: doses) { Calendar.current.startOfDay(for: $0.date) }
                ForEach(days.keys.sorted(by: >), id: \.self) { day in
                    Section {
                        ForEach(days[day]!.sorted { $0.date > $1.date }) { d in
                            Button { editing = d } label: {
                                HStack { Text(Say.clock(d.date)).foregroundStyle(Theme.soft); Spacer(); Text(Say.units(d.units, subject: true)).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink) }
                            }
                            .swipeActions { Button("حذف", role: .destructive) { model.remove(d.id); reload() } }
                        }
                    } header: {
                        HStack { Text(Say.day(day)); Spacer(); Text("المجموع \(Say.units(days[day]!.reduce(0) { $0 + $1.units }, subject: true))") }
                    }
                }
                if doses.isEmpty { Text("لا توجد جرعات في آخر 60 يوماً.").foregroundStyle(Theme.soft) }
            }
            .sheetStyle("سجل الجرعات") { dismiss() }
        }
        .onAppear(perform: reload)
        .sheet(item: $editing, onDismiss: reload) { DoseEditor(dose: $0) }
    }

    private func reload() { doses = (try? model.database.doses(from: Date().addingTimeInterval(-60 * 86400))) ?? [] }
}

private struct DoseEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var dose: Dose

    var body: some View {
        VStack(spacing: 18) {
            Text("تصحيح الجرعة").font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink)
            DoseDial(units: $dose.units).frame(width: 150, height: 150)
            DatePicker("الوقت", selection: $dose.date, in: ...Date()).font(Theme.sans(16))
            Button { model.change(dose); dismiss() } label: { Text("حفظ").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(Solid(color: Theme.dose))
        }
        .padding(24)
        .presentationDetents([.height(400)])
        .presentationBackground(Theme.paper)
        .app()
    }
}

extension View {
    /// The look and reading direction every screen shares; sheets do not inherit all of it.
    func app() -> some View {
        environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian"))
            .preferredColorScheme(.light)
            .tint(Theme.dose)
    }

    func sheetStyle(_ title: String, close: @escaping () -> Void) -> some View {
        font(Theme.sans(17))
            .scrollContentBackground(.hidden)
            .background(Theme.paper.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text(title).font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink) }
                ToolbarItem(placement: .confirmationAction) { Button("تم", action: close).font(Theme.sans(17, .bold)) }
            }
            .app()
    }
}
