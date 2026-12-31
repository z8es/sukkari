import SwiftUI

/// What was injected today, each dose with its time and a way to correct or delete it; then the last week and the averages.
struct DosesCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: Dose?
    @State private var deleting: Dose?
    @State private var showsAll = false

    private var today: [Dose] { model.doses.filter { Calendar.current.isDateInToday($0.date) }.reversed() }

    var body: some View {
        let t = model.tally
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Title("جرعاتك")
                Spacer()
                Button { showsAll = true } label: { Text("السجل كاملاً").font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.dose).frame(minHeight: 44) }
            }
            .frame(height: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(t.today.shots == 0 ? "لا جرعات مسجلة اليوم." : "اليوم \(Say.units(t.today.units, subject: true)) في \(Say.shots(t.today.shots)).")
                    .font(Theme.sans(17, .medium)).foregroundStyle(Theme.ink)
                ForEach(today) { row($0) }
            }
            if !t.days.isEmpty {
                Week(tally: t)
                averages(t)
            }
        }
        .card()
        .sheet(item: $editing) { DoseEditor(dose: $0) }
        .sheet(isPresented: $showsAll) { DoseLog() }
        .confirmationDialog(deleting.map { "تحذف جرعة \(Say.units($0.units)) الساعة \(Say.clock($0.date))؟" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("احذفها", role: .destructive) { if let d = deleting { withAnimation(.snappy) { model.remove(d.id) } }; deleting = nil }
            Button("أبقها", role: .cancel) { deleting = nil }
        }
    }

    private func row(_ d: Dose) -> some View {
        HStack(spacing: 12) {
            DoseFlag(units: d.units)
            Text(Say.clock(d.date)).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
            Text(Say.ago(d.date, now: Date())).font(Theme.sans(14, relativeTo: .footnote)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button { editing = d } label: { Image(systemName: "pencil").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .foregroundStyle(Theme.dose).accessibilityLabel("عدّل جرعة \(Say.clock(d.date))")
            Button { deleting = d } label: { Image(systemName: "trash").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .foregroundStyle(Theme.low).accessibilityLabel("احذف جرعة \(Say.clock(d.date))")
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.7) }
    }

    private func averages(_ t: DoseTally) -> some View {
        let spans = Span.allCases.filter { $0 != .today }
        return VStack(alignment: .leading, spacing: 8) {
            Text("متوسطك في اليوم").font(Theme.sans(15, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.ink)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 9) {
                GridRow {
                    Text(" ")
                    ForEach(spans) { Text("آخر \($0.label)").frame(maxWidth: .infinity, alignment: .leading) }
                }
                .font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft)
                line("وحدات", spans.map { t.average($0)?.units })
                line("إبر", spans.map { t.average($0)?.shots })
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            if let q = t.average(.quarter) {
                Text("من \(Say.days(q.days)) سجّلت فيها جرعات، واليوم غير محسوب لأنه لم ينتهِ.").font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func line(_ name: String, _ values: [Double?]) -> some View {
        GridRow {
            Text(name).font(Theme.sans(15)).foregroundStyle(Theme.ink)
            ForEach(values.indices, id: \.self) { i in
                Text(values[i].map(Say.decimal) ?? "-").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Seven columns: the units of each day as height, the injections under the day's name.
    private struct Week: View {
        var tally: DoseTally

        var body: some View {
            let calendar = Calendar.current
            let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: tally.today.date) }.map { d in
                d == tally.today.date ? tally.today : tally.days.first { $0.date == d } ?? .init(date: d)
            }
            let top = Double(max(10, days.map(\.units).max() ?? 0))
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days) { d in
                    let isToday = d.date == tally.today.date
                    VStack(spacing: 3) {
                        Text(d.shots == 0 ? " " : "\(d.units)").font(Theme.sans(14, .bold, relativeTo: .footnote)).foregroundStyle(Theme.ink)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(d.shots == 0 ? Theme.line : isToday ? Theme.dose : Theme.dose.opacity(0.45))
                            .frame(height: max(3, 56 * Double(d.units) / top))
                        Text(isToday ? "اليوم" : Say.weekday(d.date)).font(Theme.sans(11, isToday ? .bold : .regular, relativeTo: .caption2)).foregroundStyle(Theme.ink)
                        Text(d.shots == 0 ? "لا شيء" : Say.shots(d.shots, subject: true)).font(Theme.sans(11, relativeTo: .caption2)).foregroundStyle(Theme.soft)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Say.day(d.date)): \(Say.units(d.units, subject: true)) في \(Say.shots(d.shots))")
                }
            }
        }
    }
}

// MARK: When it was taken

/// The last minutes within one touch, and any other time in a sheet.
struct DoseTimeRow: View {
    @Binding var when: DoseWhen
    @State private var picks = false

    var body: some View {
        HStack(spacing: 6) {
            chip("الآن", isOn: when == .ago(0)) { when = .ago(0) }
            ForEach([5, 10, 15], id: \.self) { m in chip("قبل \(m) د", isOn: when == .ago(m)) { when = .ago(m) } }
            chip(exact ?? "وقت أدق", isOn: exact != nil, icon: "clock") { picks = true }
        }
        .sheet(isPresented: $picks) { DoseTimeSheet(when: $when) }
        #if DEBUG
        .task { if Demo.has("time") { picks = true } }
        #endif
    }

    /// The chosen time, when it is none of the ones beside it.
    private var exact: String? {
        switch when {
        case .ago(let m): return [0, 5, 10, 15].contains(m) ? nil : "قبل \(m) د"
        case .at(let d): return Say.clock(d)
        }
    }

    private func chip(_ text: String, isOn: Bool, icon: String? = nil, _ act: @escaping () -> Void) -> some View {
        Button { UISelectionFeedbackGenerator().selectionChanged(); act() } label: {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(text).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(Theme.sans(14, isOn ? .bold : .medium, relativeTo: .subheadline))
            .foregroundStyle(isOn ? .white : Theme.ink)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(isOn ? Theme.dose : Theme.paper, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(isOn ? .clear : Theme.line))
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct DoseTimeSheet: View {
    @Binding var when: DoseWhen
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        VStack(spacing: 18) {
            Text("متى أخذتها؟").font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink)
            DoseTimePicker(date: $date)
            Button { when = .at(date); dismiss() } label: { Text("اعتمد الوقت").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(Solid(color: Theme.dose))
        }
        .padding(24)
        .onAppear { date = when.date(now: Date()) }
        .presentationDetents([.height(490)])
        .presentationBackground(Theme.paper)
        .app()
    }
}

/// A time to the minute: the last five minutes one by one, a minute back or forward, and a wheel for anything earlier.
struct DoseTimePicker: View {
    @Binding var date: Date
    /// How far back the wheel turns.
    var days = 1.0

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                step("minus", by: -60, "دقيقة قبل")
                VStack(spacing: 0) {
                    Text(Say.clock(date)).font(Theme.number(38)).foregroundStyle(Theme.ink).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(Say.line(Say.day(date) == "اليوم" ? "" : Say.day(date), Say.ago(date, now: Date())).trimmingCharacters(in: .whitespaces)).font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
                }
                .frame(maxWidth: .infinity)
                step("plus", by: 60, "دقيقة بعد")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("قبل كم دقيقة؟").font(Theme.sans(14, .medium, relativeTo: .footnote)).foregroundStyle(Theme.soft)
                HStack(spacing: 6) {
                    ForEach(0...5, id: \.self) { m in
                        Button { UISelectionFeedbackGenerator().selectionChanged(); withAnimation(.snappy(duration: 0.2)) { date = Date().addingTimeInterval(-Double(m) * 60) } } label: {
                            Text(m == 0 ? "الآن" : "\(m)")
                                .font(Theme.sans(17, .bold)).foregroundStyle(isAgo(m) ? .white : Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(isAgo(m) ? Theme.dose : Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isAgo(m) ? .clear : Theme.line))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(m == 0 ? "الآن" : "قبل " + Say.duration(minutes: m))
                    }
                }
            }
            DatePicker("الوقت", selection: $date, in: Date().addingTimeInterval(-days * 86400)...Date())
                .datePickerStyle(.wheel).labelsHidden().frame(height: 150).clipped()
        }
    }

    private func isAgo(_ m: Int) -> Bool { Int((Date().timeIntervalSince(date) / 60).rounded()) == m }

    private func step(_ sign: String, by seconds: Double, _ label: String) -> some View {
        Button {
            let next = date.addingTimeInterval(seconds)
            guard next <= Date().addingTimeInterval(30) else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.snappy(duration: 0.15)) { date = min(next, Date()) }
        } label: {
            Image(systemName: sign).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.dose)
                .frame(width: 52, height: 52).background(Theme.dose.opacity(0.12), in: Circle())
        }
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
            VStack(spacing: 18) {
                Text("تعديل الجرعة").font(Theme.sans(20, .bold)).foregroundStyle(Theme.ink)
                DoseDial(units: $dose.units, isTurning: $isTurning).frame(width: 150, height: 150)
                DoseTimePicker(date: $dose.date, days: 92)
                Button { model.change(dose); dismiss() } label: { Text("احفظ التعديل").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(Solid(color: Theme.dose))
                Button { asks = true } label: { Label("احذف الجرعة", systemImage: "trash").font(Theme.sans(17, .medium)).foregroundStyle(Theme.low).frame(maxWidth: .infinity, minHeight: 48) }.buttonStyle(Outline())
            }
            .padding(24)
        }
        .scrollDisabled(isTurning)
        .confirmationDialog("تحذف هذه الجرعة؟", isPresented: $asks, titleVisibility: .visible) {
            Button("احذفها", role: .destructive) { model.remove(dose.id); dismiss() }
            Button("أبقها", role: .cancel) {}
        }
        .presentationDetents([.large])
        .presentationBackground(Theme.paper)
        .app()
    }
}
