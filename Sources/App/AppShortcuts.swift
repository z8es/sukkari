import AppIntents

struct SukkariShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogDoseIntent(), phrases: ["سجّل جرعة في \(.applicationName)", "جرعة في \(.applicationName)"],
                    shortTitle: "سجّل جرعة", systemImageName: "syringe")
        AppShortcut(intent: OpenDialIntent(), phrases: ["افتح عجلة الجرعة في \(.applicationName)"],
                    shortTitle: "عجلة الجرعة", systemImageName: "dial.medium")
        AppShortcut(intent: OpenCameraIntent(), phrases: ["صوّر وجبتي في \(.applicationName)", "صوّر الوجبة في \(.applicationName)"],
                    shortTitle: "صوّر وجبتي", systemImageName: "camera")
        AppShortcut(intent: TakeSugarIntent(), phrases: ["أخذت كارب سريع في \(.applicationName)", "أخذت سكر في \(.applicationName)"],
                    shortTitle: "أخذت كارب سريع", systemImageName: "bolt.fill")
    }
}

/// One press to the camera, also from the Action button and Back Tap.
struct OpenCameraIntent: AppIntent {
    static var title: LocalizedStringResource = "صوّر وجبتي"
    static var openAppWhenRun = true
    @MainActor static var open: () -> Void = {}

    func perform() async throws -> some IntentResult {
        await MainActor.run { Self.open() }
        return .result()
    }
}

/// Fifteen grams of sugar with one press, without opening the app: the Action button, Back Tap or Siri.
struct TakeSugarIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "أخذت كارب سريع"
    @MainActor static var take: () -> Void = {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run { Self.take() }
        return .result(dialog: "سُجّل \(Meal.fastGrams) غ. راقب الرقم بعد 15 دقيقة.")
    }
}
