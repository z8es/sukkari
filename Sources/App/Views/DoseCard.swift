import SwiftUI

/// Always on the first screen: turn the wheel, press once. The time is now unless the word under the button is touched.
struct DoseCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var units = 4
    @State private var touched = false
    @State private var when = DoseWhen.ago(0)
    @State private var picksTime = false
    @State private var editing: Dose?
    @State private var repeated: Dose?
    @State private var glow = false
    let now: Date
    var isTurning: Binding<Bool> = .constant(false)

    var body: some View {
        HStack(spacing: 22) {
            DoseDial(units: Binding(get: { units }, set: { units = $0; touched = true }), isTurning: isTurning)
                .frame(width: 112, height: 138)
            VStack(spacing: 6) { if let gone = model.justRemoved { removed(gone) } else if let done = model.justLogged { logged(done) } else { entry } }
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(glow ? Theme.dose : .clear, lineWidth: 2.5))
        .onAppear { units = model.usualUnits(at: now) }
        .onChange(of: model.dialPulse) {
            touched = false
            units = model.usualUnits()
            withAnimation(.easeOut(duration: 0.25)) { glow = true }
            withAnimation(.easeOut(duration: 0.9).delay(1)) { glow = false }
        }
        .onChange(of: model.justLogged) { _, new in if new == nil { touched = false; units = model.usualUnits() } }
        .onChange(of: Int(now.timeIntervalSince1970 / 900)) { if !touched { units = model.usualUnits(at: now) } }
        .sheet(isPresented: $picksTime) { DoseTimeSheet(when: $when) }
        .sheet(item: $editing) { DoseEditor(dose: $0) }
        .confirmationDialog("سجّلت \(Say.units(units)) \(repeated.map { Say.ago($0.date, now: Date()) } ?? "")", isPresented: Binding(get: { repeated != nil }, set: { if !$0 { repeated = nil } }), titleVisibility: .visible) {
            Button("سجّل جرعة ثانية") { commit() }
            Button("لا، هي نفسها", role: .cancel) {}
        }
        #if DEBUG
        .task { if Demo.has("time") { picksTime = true } }
        #endif
    }

    @ViewBuilder private var entry: some View {
        Button { save() } label: {
            Text("سجّل \(Say.units(units))")
                .font(Theme.sans(20, .bold, relativeTo: .title3))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentTransition(.numericText(value: Double(units)))
        }
        .buttonStyle(Solid(color: Theme.dose))
        Button { picksTime = true } label: {
            HStack(spacing: 6) {
                Text(when.label)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .font(Theme.sans(16, .medium, relativeTo: .callout))
            .foregroundStyle(Theme.dose)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("وقت الجرعة: " + when.label)
    }

    @ViewBuilder private func logged(_ dose: Dose) -> some View {
        Label { Text("سُجّلت \(Say.units(dose.units, subject: true))") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.land) }
            .font(Theme.sans(19, .bold, relativeTo: .title3))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        Text("الساعة \(Say.clock(dose.date))").font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.soft)
        HStack(spacing: 0) {
            Button { editing = dose } label: { Text("عدّلها").foregroundStyle(Theme.dose).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
            Button { model.remove(dose.id) } label: { Text("احذفها").foregroundStyle(Theme.low).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
        }
        .font(Theme.sans(16, .medium, relativeTo: .callout))
        .buttonStyle(.plain)
        .task(id: dose.id) {
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { model.dismissLogged() }
        }
    }

    @ViewBuilder private func removed(_ dose: Dose) -> some View {
        Text("حُذفت \(Say.units(dose.units, subject: true))").font(Theme.sans(19, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
        Button { model.restore() } label: { Text("تراجع").font(Theme.sans(18, .bold)).foregroundStyle(Theme.dose).frame(maxWidth: .infinity, minHeight: 50).background(Theme.dose.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
            .buttonStyle(.plain)
            .task(id: dose.id) {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { model.dismissRemoved() }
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
            .background(color, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
