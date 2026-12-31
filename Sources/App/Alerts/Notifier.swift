import Foundation
import UserNotifications

/// Turns alerts into notifications and hears the answers given on them.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Answer { case openDial, remindLater, treated, sugar }

    var onAnswer: ((Answer) -> Void)?
    private let center = UNUserNotificationCenter.current()

    private enum Category { static let rise = "rise", low = "low", plain = "plain" }
    private enum Action { static let log = "log", later = "later", treated = "treated", sugar = "sugar" }
    static let signalID = "signal-lost"

    func start() {
        center.delegate = self
        let log = UNNotificationAction(identifier: Action.log, title: "سجّل الجرعة", options: [.foreground])
        let later = UNNotificationAction(identifier: Action.later, title: "ذكّرني بعد 15 دقيقة", options: [])
        let treated = UNNotificationAction(identifier: Action.treated, title: "عالجته", options: [])
        let sugar = UNNotificationAction(identifier: Action.sugar, title: "أخذت \(Meal.fastGrams) غ كارب سريع", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Category.rise, actions: [log, later], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.low, actions: [sugar, treated], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.plain, actions: [], intentIdentifiers: []),
        ])
    }

    func allow() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false }
    func isAllowed() async -> Bool { await center.notificationSettings().authorizationStatus == .authorized }

    func send(_ alert: Alert) {
        let c = UNMutableNotificationContent()
        c.title = alert.title
        c.body = alert.body
        c.threadIdentifier = alert.kind.isLow ? "low" : "glucose"
        c.categoryIdentifier = alert.kind.isLow ? Category.low : alert.kind == .risingNoDose ? Category.rise : Category.plain
        c.sound = Self.sound(alert.kind)
        c.interruptionLevel = Self.level(alert.kind)
        c.relevanceScore = alert.kind.isLow ? 1 : 0.5
        // One slot per kind: a newer word on the same matter replaces the older one.
        center.removeDeliveredNotifications(withIdentifiers: [alert.kind.rawValue])
        if alert.kind == .recovered || alert.kind == .low { center.removeDeliveredNotifications(withIdentifiers: [AlertKind.lowEarly, .lowSoon, .urgentLow, .low].map(\.rawValue)) }
        center.add(UNNotificationRequest(identifier: alert.kind.rawValue, content: c, trigger: nil))
    }

    private static func sound(_ kind: AlertKind) -> UNNotificationSound? {
        func file(_ n: String) -> UNNotificationSound { UNNotificationSound(named: UNNotificationSoundName(n)) }
        switch kind {
        case .urgentLow, .low: return file("low.wav")
        case .lowSoon, .lowEarly, .nightRisk, .fallingFast: return file("falling.wav")
        case .risingNoDose, .risingFast, .highStuck: return file("rising.wav")
        case .doseEnding: return file("dose.wav")
        case .signalLost: return .default
        case .recovered: return nil
        }
    }

    private static func level(_ kind: AlertKind) -> UNNotificationInterruptionLevel {
        switch kind {
        case .urgentLow, .low, .lowSoon, .lowEarly, .nightRisk, .fallingFast, .signalLost: return .timeSensitive
        case .risingNoDose, .risingFast, .highStuck, .doseEnding: return .active
        case .recovered: return .passive
        }
    }

    /// Set again after every reading, so it only ever goes off when readings have really stopped.
    func armSignalLost(after last: Date) {
        let c = UNMutableNotificationContent()
        c.title = "توقفت القراءات"
        c.body = "آخر قراءة الساعة \(Say.clock(last)). تنبيهات سكري متوقفة حتى يعود الاتصال، فاعتمد على تطبيق Dexcom."
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        let wait = max(60, last.addingTimeInterval(25 * 60).timeIntervalSinceNow)
        center.add(UNNotificationRequest(identifier: Self.signalID, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }

    static func doseID(_ dose: Dose) -> String { "dose-\(dose.id.uuidString)" }

    /// Waiting on the phone from the moment the dose is logged, and rewritten with fresh numbers after every
    /// reading. It arrives even if the app never wakes again.
    func scheduleDoseEnd(_ dose: Dose, rules: AlertRules, latest: GlucoseReading?, rate: Double?, forecast: Forecast?, others: [Dose]) {
        let end = dose.date.addingTimeInterval(Double(rules.doseMinutes) * 60)
        let when = end.addingTimeInterval(-Double(rules.doseLeadMinutes) * 60)
        guard when.timeIntervalSinceNow > 1 else { return }
        let c = UNMutableNotificationContent()
        c.title = "تنتهي جرعتك بعد \(Say.duration(minutes: rules.doseLeadMinutes))"
        c.body = Self.doseEndBody(dose, latest: latest, rate: rate, forecast: forecast, others: others, rules: rules, at: when)
        c.sound = Self.sound(.doseEnding)
        c.interruptionLevel = .active
        c.categoryIdentifier = Category.plain
        center.add(UNNotificationRequest(identifier: Self.doseID(dose), content: c,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: when.timeIntervalSinceNow, repeats: false)))
    }

    static func doseEndBody(_ dose: Dose, latest: GlucoseReading?, rate: Double?, forecast: Forecast?, others: [Dose], rules: AlertRules, at when: Date) -> String {
        var body = "\(Say.units(dose.units, subject: true)) من الساعة \(Say.clock(dose.date))."
        if let latest, abs(when.timeIntervalSince(latest.date)) < 12 * 60 {
            body += " سكرك \(latest.display)، \(AlertEngine.change(rate))."
        }
        let stillOn = others.filter { $0.id != dose.id && $0.date > dose.date && $0.date.addingTimeInterval(Double(rules.doseMinutes) * 60) > when.addingTimeInterval(Double(rules.doseLeadMinutes) * 60) }
        if let next = stillOn.last {
            body += " وتبقى جرعة \(Say.units(next.units)) حتى \(Say.clock(next.date.addingTimeInterval(Double(rules.doseMinutes) * 60)))."
        }
        return body
    }

    func cancelDoseEnd(_ id: UUID) { center.removePendingNotificationRequests(withIdentifiers: ["dose-\(id.uuidString)"]) }

    static let laterID = "meal-later"

    /// The second part of a fatty meal's dose. The words are written again after every reading.
    func scheduleLater(_ m: Meal, latest: GlucoseReading?, lowAhead: Bool) {
        guard m.later > 0, let when = m.laterAt, when.timeIntervalSinceNow > 1 else { return }
        let c = UNMutableNotificationContent()
        c.title = "باقي جرعة وجبتك"
        c.body = MealWatch.laterBody(m, latest: latest, lowAhead: lowAhead, at: when)
        c.sound = Self.sound(.risingNoDose)
        c.interruptionLevel = .timeSensitive
        c.categoryIdentifier = Category.rise
        center.add(UNNotificationRequest(identifier: Self.laterID, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: when.timeIntervalSinceNow, repeats: false)))
    }

    func cancelLater() { center.removePendingNotificationRequests(withIdentifiers: [Self.laterID]) }

    /// Something the person asked Claude to say later.
    func remind(_ text: String, minutes: Int) {
        let c = UNMutableNotificationContent()
        c.title = "تذكير"
        c.body = text
        c.sound = .default
        center.add(UNNotificationRequest(identifier: "remind-\(UUID().uuidString)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(max(1, minutes)) * 60, repeats: false)))
    }

    func remindRise() {
        let c = UNMutableNotificationContent()
        c.title = "تذكير بالجرعة"
        c.body = "طلبت التذكير قبل 15 دقيقة. إذا أخذت جرعتك فسجّلها."
        c.sound = Self.sound(.risingNoDose)
        c.categoryIdentifier = Category.rise
        center.add(UNNotificationRequest(identifier: "rise-later", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false)))
    }

    func cancelRiseReminder() {
        center.removePendingNotificationRequests(withIdentifiers: ["rise-later"])
        center.removeDeliveredNotifications(withIdentifiers: ["rise-later", AlertKind.risingNoDose.rawValue])
    }

    func note(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.interruptionLevel = .passive
        center.add(UNNotificationRequest(identifier: "note", content: c, trigger: nil))
    }

    // MARK: Answers

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let answer: Answer?
        switch response.actionIdentifier {
        case Action.log: answer = .openDial
        case Action.later: answer = .remindLater
        case Action.treated: answer = .treated
        case Action.sugar: answer = .sugar
        default: answer = response.notification.request.content.categoryIdentifier == Category.rise ? .openDial : nil
        }
        DispatchQueue.main.async {
            if let answer { self.onAnswer?(answer) }
            done()
        }
    }
}
