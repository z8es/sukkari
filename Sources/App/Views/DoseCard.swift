import SwiftUI

/// Always on the first screen: turn the wheel, press once.
struct DoseCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var units = 4
    @State private var touched = false
    @State private var when = DoseWhen.ago(0)
    @State private var editing: Dose?
    @State private var repeated: Dose?
    @State private var glow = false
    let now: Date
    var isTurning: Binding<Bool> = .constant(false)

    var body: some View {
        let active = model.activeDoses(at: now)
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                DoseDial(units: Binding(get: { units }, set: { units = $0; touched = true }), isTurning: isTurning)
                    .frame(width: 124, height: 150)
                VStack(alignment: .leading, spacing: 14) {
                    if let done = model.justLogged {
                        logged(done)
                    } else {
                        context(active)
                        Button { save() } label: {
                            Text("سجّل \(Say.units(units))")
                                .font(Theme.sans(20, .bold, relativeTo: .title3))
                                .frame(maxWidth: .infinity, minHeight: 60)
                                .contentTransition(.numericText(value: Double(units)))
                        }
                        .buttonStyle(Solid(color: Theme.dose))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.justLogged == nil { DoseTimeRow(when: $when) }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(glow ? Theme.dose : Theme.line, lineWidth: glow ? 2.5 : 1))
        .onAppear { units = model.usualUnits(at: now) }
        .onChange(of: model.dialPulse) {
            touched = false
            units = model.usualUnits()
            withAnimation(.easeOut(duration: 0.25)) { glow = true }
            withAnimation(.easeOut(duration: 0.9).delay(1)) { glow = false }
        }
        .onChange(of: model.justLogged) { _, new in if new == nil { touched = false; units = model.usualUnits() } }
        .onChange(of: Int(now.timeIntervalSince1970 / 900)) { if !touched { units = model.usualUnits(at: now) } }
        .sheet(item: $editing) { DoseEditor(dose: $0) }
        .confirmationDialog("سجّلت \(Say.units(units)) \(repeated.map { Say.ago($0.date, now: Date()) } ?? "")", isPresented: Binding(get: { repeated != nil }, set: { if !$0 { repeated = nil } }), titleVisibility: .visible) {
            Button("سجّل جرعة ثانية") { commit() }
            Button("لا، هي نفسها", role: .cancel) {}
        }
    }

    /// "جرعة 6 وحدات تعمل", or how many are and the size of the newest.
    static func working(_ active: [Dose]) -> String {
        guard let last = active.last else { return "" }
        if active.count == 1 { return "جرعة \(Say.units(last.units)) تعمل" }
        let many = active.count == 2 ? "جرعتان تعملان" : "\(Say.doses(active.count)) تعمل"
        return "\(many)، آخرها \(Say.units(last.units, subject: true))"
    }

    @ViewBuilder private func context(_ active: [Dose]) -> some View {
        if let last = active.last {
            let end = last.date.addingTimeInterval(Double(model.settings.rules.doseMinutes) * 60)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(Self.working(active))
                    Spacer(minLength: 4)
                    Text(end, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 74, alignment: .trailing)
                }
                .font(Theme.sans(14, .medium, relativeTo: .subheadline))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                ProgressView(value: min(1, max(0, now.timeIntervalSince(last.date) / end.timeIntervalSince(last.date)))).tint(Theme.dose)
            }
        } else {
            Text(model.doses.last.map { "آخر جرعة \(Say.units($0.units)) \(Say.ago($0.date, now: now))" } ?? "لا توجد جرعات مسجلة بعد")
                .font(Theme.sans(14, relativeTo: .subheadline))
                .foregroundStyle(Theme.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func logged(_ dose: Dose) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text("سُجّلت \(Say.units(dose.units, subject: true))").font(Theme.sans(20, .bold, relativeTo: .title3)) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.land) }
                .foregroundStyle(Theme.ink)
            Text("الساعة \(Say.clock(dose.date))، وسأنبهك \(Say.clock(dose.date.addingTimeInterval(Double(model.settings.rules.doseMinutes - model.settings.rules.doseLeadMinutes) * 60))) قبل أن تنتهي.")
                .font(Theme.sans(14, relativeTo: .subheadline))
                .foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { editing = dose } label: { Text("عدّلها").font(Theme.sans(16, .medium)).frame(maxWidth: .infinity, minHeight: 44) }
                Button { model.remove(dose.id) } label: { Text("احذفها").font(Theme.sans(16, .medium)).foregroundStyle(Theme.low).frame(maxWidth: .infinity, minHeight: 44) }
            }
            .buttonStyle(Outline())
        }
        .task(id: dose.id) {
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { model.dismissLogged() }
        }
    }

    private func save() {
        if let same = model.looksRepeated(units, at: when.date(now: Date())) { repeated = same } else { commit() }
    }

    private func commit() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        model.log(units: units, at: when.date(now: Date()))
        when = .ago(0)
        touched = false
    }
}

struct Solid: ButtonStyle {
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Outline: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.ink)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
