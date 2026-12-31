import AppIntents
import WidgetKit

struct StepUnitsIntent: AppIntent {
    static var title: LocalizedStringResource = "تغيير عدد الوحدات"
    static var isDiscoverable = false
    @Parameter(title: "التغيير") var by: Int

    init() { by = 1 }
    init(_ by: Int) { self.by = by }

    func perform() async throws -> some IntentResult {
        DosePad.step(by)
        return .result()
    }
}

/// Does nothing itself: after any press iOS draws the widget again, with the newest reading.
struct RefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "تحديث القراءة"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult { .result() }
}

/// `LiveActivityIntent` makes the system run this inside the app, so the dose is stored, its reminder
/// set and the lock screen card started without opening anything.
struct SaveDoseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "حفظ الجرعة"
    static var isDiscoverable = false
    @Parameter(title: "الوحدات") var units: Int

    init() { units = 1 }
    init(_ units: Int) { self.units = units }

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let dose = Dose(date: Date(), units: DosePad.clamp(units), source: .widget)
            DoseGate.save(dose)
            DosePad.remember(dose)
            DosePad.clear()
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}

struct UndoDoseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "التراجع عن الجرعة"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let id = DosePad.undoable() { DoseGate.remove(id) }
            DosePad.forget()
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}

/// For Siri, Shortcuts and Back Tap: "سجّل 6 وحدات في سكري".
struct LogDoseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "سجّل جرعة"
    static var description = IntentDescription("يسجل جرعة سريعة المفعول الآن.")
    @Parameter(title: "الوحدات", inclusiveRange: (1, 40)) var units: Int

    static var parameterSummary: some ParameterSummary { Summary("سجّل \(\.$units) وحدات") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let n = units
        await MainActor.run {
            let dose = Dose(date: Date(), units: DosePad.clamp(n), source: .widget)
            DoseGate.save(dose)
            DosePad.remember(dose)
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result(dialog: "سُجّلت \(Say.units(n, subject: true)).")
    }
}

/// One press from the Lock Screen or Control Center to the wheel.
struct OpenDialIntent: AppIntent {
    static var title: LocalizedStringResource = "افتح عجلة الجرعة"
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run { DoseGate.openDial() }
        return .result()
    }
}
