import SwiftUI

/// Always on the first screen: turn the wheel, press once. The time is now, or one, two or three minutes ago; any other is set
/// afterwards, by touching the dose on the chart.
struct DoseCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var units = 4
    @State private var touched = false
    @State private var minutesAgo = 0
    @State private var editing: Dose?
    @State private var repeated: Dose?
    @State private var glow = false
    let now: Date
    var isTurning: Binding<Bool> = .constant(false)
    var openCamera: () -> Void = {}

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 22) {
                DoseDial(units: Binding(get: { units }, set: { units = $0; touched = true }), isTurning: isTurning)
                    .frame(width: 112, height: 126)
                VStack(spacing: 8) { if let t = model.justTaken { taken(t) } else if let gone = model.justRemoved { removed(gone) } else if let done = model.justLogged { logged(done) } else { entry } }
                    .frame(maxWidth: .infinity)
            }
            MinuteChips(chosen: minutesAgo) { m in
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.snappy(duration: 0.2)) { minutesAgo = m }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 12)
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
        .sheet(item: $editing) { DoseEditor(dose: $0) }
        .confirmationDialog("سجّلت \(Say.units(units)) \(repeated.map { Say.ago($0.date, now: Date()) } ?? "")", isPresented: Binding(get: { repeated != nil }, set: { if !$0 { repeated = nil } }), titleVisibility: .visible) {
            Button("سجّل جرعة ثانية") { commit() }
            Button("لا، هي نفسها", role: .cancel) {}
        }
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
        HStack(spacing: 8) {
            Button(action: openCamera) { small("وجبة", "camera.fill", Theme.dose) }.accessibilityLabel("صوّر وجبتك")
            Button { UINotificationFeedbackGenerator().notificationOccurred(.success); model.takeSugar() } label: { small("\(Meal.fastGrams) غ سريع", "bolt.fill", Theme.high) }.accessibilityLabel("أخذت \(Meal.fastGrams) غ كارب سريع")
        }
        .buttonStyle(.plain)
    }

    private func small(_ text: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 6) { Image(systemName: symbol).font(.system(size: 15, weight: .bold)); Text(text).font(Theme.sans(16, .bold)).lineLimit(1).minimumScaleFactor(0.75) }
            .foregroundStyle(color).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 50).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
    }

    @ViewBuilder private func taken(_ m: Meal) -> some View {
        Label { Text("سُجّل \(m.carbs) غ سريع") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.land) }
            .font(Theme.sans(19, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
        Text("راقب الرقم بعد 15 دقيقة").font(Theme.sans(14, relativeTo: .subheadline)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
        Button { model.undoSugar() } label: { Text("تراجع").font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose).frame(maxWidth: .infinity, minHeight: 46).background(Theme.dose.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
            .buttonStyle(.plain)
            .task(id: m.id) {
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { model.dismissTaken() }
            }
    }

    private var date: Date { Date().addingTimeInterval(-Double(minutesAgo) * 60) }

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
        if let same = model.looksRepeated(units, at: date) { repeated = same } else { commit() }
    }

    private func commit() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        model.log(units: units, at: date)
        minutesAgo = 0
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
