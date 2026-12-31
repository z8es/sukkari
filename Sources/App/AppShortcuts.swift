import AppIntents

struct SukkariShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogDoseIntent(), phrases: ["سجّل جرعة في \(.applicationName)", "جرعة في \(.applicationName)"],
                    shortTitle: "سجّل جرعة", systemImageName: "syringe")
        AppShortcut(intent: OpenDialIntent(), phrases: ["افتح عجلة الجرعة في \(.applicationName)"],
                    shortTitle: "عجلة الجرعة", systemImageName: "dial.medium")
    }
}
