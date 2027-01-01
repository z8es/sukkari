import Foundation
import SwiftUI
import UIKit
import WidgetKit
import os.log

struct AppSettings: Codable, Equatable {
    var rules = AlertRules()
    var meal = MealRules()
    var caution = Trainer.Caution.balanced
    var loud = LoudAlarm.Mode.night
    var lockScreenCard = true
    /// Shares with Apple Health: glucose and steps in, doses and carbohydrate out.
    var health = false
    /// Keeps a copy on the person's own server, for Claude to read through the connector.
    var cloud = false
    /// Claude looks along by himself after a meal, a fast change and in the morning.
    var follows = true
    var dailyReview = true
    var finishedSetup = false
    var monthlySpend: [String: Double] = [:]

    private static let key = "settings"
    static func load(_ d: UserDefaults) -> AppSettings { d.data(forKey: key).flatMap(read) ?? AppSettings() }

    /// A newer version may have settings that the saved copy lacks: keep what was chosen, default the rest.
    static func read(_ data: Data) -> AppSettings? {
        func object(_ d: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
        func lay(_ top: [String: Any], over base: [String: Any]) -> [String: Any] {
            base.merging(top) { b, t in
                guard let b = b as? [String: Any], let t = t as? [String: Any] else { return t }
                return lay(t, over: b)
            }
        }
        guard let saved = object(data), let fresh = (try? JSONEncoder().encode(AppSettings())).flatMap(object),
              let whole = try? JSONSerialization.data(withJSONObject: lay(saved, over: fresh)) else { return nil }
        return try? JSONDecoder().decode(AppSettings.self, from: whole)
    }

    func save(_ d: UserDefaults) { if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) } }
}

/// The app's single source of truth. Lives from launch, also when iOS wakes the app in the background,
/// and is used from the main thread only.
final class AppModel: ObservableObject {
    @Published private(set) var recent: [GlucoseReading] = []
    @Published private(set) var doses: [Dose] = []
    /// The last three months, oldest first.
    @Published private(set) var meals: [Meal] = []
    @Published private(set) var mealResults: [MealResult] = []
    @Published private(set) var advice: RatioAdvice?
    @Published private(set) var habits: [MealHabit] = []
    /// Lows of the last thirty days, newest first, and the share under 70 over two weeks with nothing left out.
    @Published private(set) var lows: [LowSpell] = []
    @Published private(set) var rawBelow = 0.0
    /// What Claude expected over the last sixty days, oldest first, and how far off it was.
    @Published private(set) var expected: [Expected] = []
    @Published private(set) var misses: [Expected.Miss] = []
    @Published private(set) var activity = StepLog()
    @Published private(set) var activityFindings: [Insight] = []
    @Published private(set) var status: SensorLink.Status
    @Published private(set) var forecast: Forecast?
    @Published private(set) var personal: PersonalModel?
    @Published private(set) var report: InsightReport?
    @Published private(set) var isLearning = false
    @Published private(set) var isAnalysing = false
    @Published private(set) var justLogged: Dose?
    /// Deleted a moment ago, and still easy to bring back.
    @Published private(set) var justRemoved: Dose?
    /// Sugar taken a moment ago.
    @Published private(set) var justTaken: Meal?
    /// Time in range and swing for today, 7, 14, 30 and 90 days, and what was injected on each day.
    @Published private(set) var balance: [Span: Stats] = [:]
    @Published private(set) var tally = DoseTally(today: .init(date: Date()))
    /// Something to say once, such as what a file brought.
    @Published var notice: String?
    /// Without notifications the app can warn no one, so the first screen says so.
    @Published private(set) var isMuted = false
    @Published var dialPulse = 0
    @Published var tab = Tab.now
    @Published var settings: AppSettings { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }

    enum Tab: Hashable { case now, insights, coach }

    let database: Database
    let notifier = Notifier()
    private let link: SensorLink
    private let card = LiveCardKeeper()
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "com.z8es.sukkari", category: "model")
    private var engine: AlertEngine
    private var pace = WidgetPace()
    private var almanacAt = Date.distantPast
    private var isWritingAlmanac = false
    /// This person's own nights, for tonight's estimate. Counted again with the almanac.
    private var nights: NightCheck.Record?
    private let live: Bool
    private(set) lazy var coach = Coach(model: self)
    private(set) lazy var cloud = CloudLink(model: self)

    private static let window: TimeInterval = 26 * 3600
    private enum Key { static let engine = "engine", personal = "personal", night = "night" }

    init(defaults: UserDefaults = .standard, database: Database? = nil, live: Bool = true) {
        self.defaults = defaults
        self.live = live
        settings = AppSettings.load(defaults)
        engine = defaults.data(forKey: Key.engine).flatMap { try? JSONDecoder().decode(AlertEngine.self, from: $0) } ?? AlertEngine()
        personal = defaults.data(forKey: Key.personal).flatMap { try? JSONDecoder().decode(PersonalModel.self, from: $0) }
        link = SensorLink(defaults: defaults)
        status = link.status
        self.database = database ?? AppModel.openDatabase()
        reload()
        refreshForecast()
        guard live else { return }

        notifier.start()
        notifier.onAnswer = { [weak self] in self?.answered($0) }
        link.onStatus = { [weak self] in self?.status = $0 }
        link.onReadings = { [weak self] in self?.receive($0, live: $1) }
        DoseGate.save = { [weak self] in self?.store($0) }
        DoseGate.remove = { [weak self] in self?.remove($0) }
        DoseGate.openDial = { [weak self] in self?.focusDial() }
        collectInbox()
        link.start()
    }

    private static func openDatabase() -> Database {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sukkari", isDirectory: true)
        let url = folder.appendingPathComponent("sukkari.sqlite")
        if let db = try? Database(url: url) { return db }
        // A damaged file must not stop the alerts. Keep it aside and start clean.
        try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent("damaged-\(Int(Date().timeIntervalSince1970)).sqlite"))
        for tail in ["-wal", "-shm"] { try? FileManager.default.removeItem(at: folder.appendingPathComponent("sukkari.sqlite" + tail)) }
        if let db = try? Database(url: url) { return db }
        return try! Database(url: nil)
    }

    private func attempt(_ what: String, _ work: () throws -> Void) {
        do { try work() } catch { logger.error("\(what, privacy: .public): \(String(describing: error), privacy: .public)") }
    }

    // MARK: What is on screen

    var latest: GlucoseReading? { recent.last }
    var sensorKnown: Bool { link.sensorName != nil }
    func liveReading(at now: Date) -> GlucoseReading? {
        guard let latest, ReadingLog.isLive(latest.date, now: now), status == .following else { return nil }
        return latest
    }
    var rate: Double? { AlertEngine.rate(recent) }
    var threshold: Double { personal?.threshold ?? Trainer.startThreshold }
    func activeDoses(at now: Date) -> [Dose] {
        let span = Double(settings.rules.doseMinutes) * 60
        return doses.filter { $0.date <= now.addingTimeInterval(60) && now < $0.date.addingTimeInterval(span) }
    }

    private var listed = ""
    /// Doses and meals as they stand, so that only a real change wakes the server.
    private func changedSinceSync() -> Bool {
        let now = doses.map { "\($0.id)\($0.units)\($0.date.timeIntervalSince1970)" }.joined() + meals.suffix(40).map { "\($0.id)\($0.carbs)\($0.date.timeIntervalSince1970)\($0.name)" }.joined()
        defer { listed = now }
        return !listed.isEmpty && listed != now
    }

    private func reload() {
        let from = Date().addingTimeInterval(-Self.window)
        attempt("load") {
            recent = try database.readings(from: from)
            doses = try database.doses(from: from)
            let now = Date()
            meals = try database.meals(from: now.addingTimeInterval(-92 * 86400))
            expected = try database.expected(from: now.addingTimeInterval(-60 * 86400))
            for span in Span.allCases { balance[span] = try database.stats(from: span.start(now), to: now) }
            if live { DispatchQueue.main.async { [weak self] in self?.cloud.touch(changed: self?.changedSinceSync() ?? false) } }
            tally = DoseTally.make(doses: try database.doses(from: now.addingTimeInterval(-92 * 86400)), now: now)
        }
    }

    // MARK: New readings

    /// The one path every reading takes: store, forecast, decide, tell.
    func receive(_ readings: [GlucoseReading], live isLive: Bool) {
        let known = recent.last?.date ?? .distantPast
        attempt("save readings") { try database.add(readings) }
        reload()
        collectInbox()
        refreshForecast()
        if isLive || readings.contains(where: { $0.date > known }) { judge(after: known) }
        if isLive { checkNight() }
        publish(mayStart: false, everything: false)
        refreshAlmanac()
        if isLive, personalIsOld(48) { learn() }
        if isLive { coach.reviewIfDue() }
        if live { cloud.touch(); coach.resume() }
    }

    private func judge(after known: Date) {
        let fresh = recent.indices.filter { recent[$0].date > max(known, engine.lastSeen ?? .distantPast) }
        for i in fresh {
            let r = recent[i], isNow = Date().timeIntervalSince(r.date) < 6 * 60
            let history = Array(recent[max(0, i - 24)...i])
            let f = isNow && i == recent.count - 1 ? forecast : Self.forecast(history, doses: doses, model: personal)
            let alerts = engine.step(.init(readings: history, doses: doses, forecast: f, threshold: threshold, rules: settings.rules))
            // A reading that arrives late still teaches the engine where things stand, but is no longer news.
            if isNow { alerts.map { MealWatch.reword($0, meals: meals, now: r.date) }.forEach(deliver) }
        }
        if let data = try? JSONEncoder().encode(engine) { defaults.set(data, forKey: Key.engine) }
    }

    /// Once a night, at bedtime, and only a word when the night looks risky.
    private func checkNight(now: Date = Date()) {
        let rules = settings.rules, calendar = Calendar.current
        guard rules.nightCheck, let latest = liveReading(at: now) else { return }
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        guard (minute - rules.bedtime + 1440) % 1440 < 45 else { return }
        // 9 pm and 4 am belong to the same night.
        let night = calendar.startOfDay(for: now.addingTimeInterval(4 * 3600))
        guard defaults.object(forKey: Key.night) as? Date != night else { return }
        defaults.set(night, forKey: Key.night)
        let past = (try? database.readings(from: now.addingTimeInterval(-60 * 86400))) ?? []
        let record = NightCheck.record(past, bedtime: rules.bedtime)
        guard record.nights >= 3, let p = NightCheck.risk(readings: recent, record: record), p >= NightCheck.limit else { return }
        deliver(Alert(kind: .nightRisk, title: "قبل النوم: احتمال هبوط \(Say.percent(p))", body: nightWords(latest, now: now), mgdl: latest.mgdl))
    }

    private func nightWords(_ latest: GlucoseReading, now: Date) -> String {
        var words = "سكرك \(latest.display)، \(AlertEngine.change(rate))."
        if let d = activeDoses(at: now).last { words += " جرعة \(Say.units(d.units)) \(Say.ago(d.date, now: now)) ما زالت تعمل." }
        return words + " راجع خطتك قبل أن تنام."
    }

    /// The same estimate for the first screen, between 9 pm and 4 am.
    func nightRisk(at now: Date) -> Double? {
        guard let record = report?.night, record.nights >= 3, liveReading(at: now) != nil else { return nil }
        return NightCheck.risk(readings: recent, record: record)
    }

    private func deliver(_ alert: Alert) {
        attempt("save alert") {
            try database.save(.init(id: UUID().uuidString, date: Date(), kind: alert.kind.rawValue, title: alert.title, body: alert.body, mgdl: alert.mgdl))
        }
        guard live else { return }
        notifier.send(alert)
        if [.risingNoDose, .risingFast, .fallingFast, .lowEarly, .highStuck, .nightRisk].contains(alert.kind) { cloud.watch("\(alert.title). \(alert.body)") }
        if [.urgentLow, .low, .lowSoon].contains(alert.kind), settings.loud.rings(at: Date()) { LoudAlarm.ring(alert.title) }
    }

    private static func forecast(_ readings: [GlucoseReading], doses: [Dose], model: PersonalModel?) -> Forecast? {
        guard let run = Run.split(readings).last, let window = run.window(endingAt: run.count - 1) ?? run.paddedWindow(), let date = run.dates.last else { return nil }
        return Forecast.make(window: window, date: date, doses: doses.filter { $0.date <= date }, model: model)
    }

    private func refreshForecast() { forecast = Self.forecast(Array(recent.suffix(40)), doses: doses, model: personal) }

    /// Notifications waiting on the phone, the widgets and the lock screen card. A reading refreshes the widgets
    /// whose picture it changes; a dose, a setting or opening the app refreshes them all.
    private func publish(mayStart: Bool, everything: Bool = true) {
        guard live else { return }
        let now = Date()
        if let latest {
            if ReadingLog.isLive(latest.date, now: now) { notifier.armSignalLost(after: latest.date) }
            if let m = waitingMeal(at: now) { notifier.scheduleLater(m, latest: latest, lowAhead: lowIsAhead) }
            for d in activeDoses(at: now) { notifier.scheduleDoseEnd(d, rules: settings.rules, latest: latest, rate: rate, forecast: forecast, others: doses) }
        }
        let s = snapshot()
        SharedBox.write(s)
        if everything {
            WidgetCenter.shared.reloadAllTimelines()
            pace.refreshed(s, now: now)
        } else {
            pace.due(s, now: now, inFront: UIApplication.shared.applicationState == .active).forEach(Self.refresh)
        }
        showCard(mayStart: mayStart)
    }

    private static func refresh(_ kind: WidgetKind) { WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue) }

    func snapshot(now: Date = Date()) -> Snapshot {
        var s = Snapshot.make(recent: recent, doses: doses, forecast: forecast, threshold: threshold, rate: rate, rules: settings.rules, night: nights ?? report?.night, now: now)
        if status != .following { s.mgdl = nil }
        s.usualUnits = usualUnits(at: now)
        s.sensorStart = link.sensorStart
        s.sensorEnd = link.sensorEnd
        return s
    }

    /// The days, nights and weeks behind the slower widgets: once an hour and after midnight, beside everything else.
    private func refreshAlmanac(force: Bool = false) {
        let now = Date(), isNewDay = !Calendar.current.isDate(almanacAt, inSameDayAs: now)
        guard live, !isWritingAlmanac, force || isNewDay || now.timeIntervalSince(almanacAt) >= 3600,
              let readings = try? database.readings(from: now.addingTimeInterval(-121 * 86400), honest: true), !readings.isEmpty else { return }
        let everything = (try? database.readings(from: now.addingTimeInterval(-60 * 86400))) ?? readings
        let doses = (try? database.doses(from: now.addingTimeInterval(-16 * 86400))) ?? []
        let labs = (try? database.labs()) ?? [], rules = settings.rules
        isWritingAlmanac = true
        almanacAt = now
        let hold = UIApplication.shared.beginBackgroundTask(withName: "almanac")
        DispatchQueue.global(qos: .utility).async {
            let almanac = Almanac.make(readings: readings, doses: doses, labs: labs, rules: rules, now: now)
            let nights = NightCheck.record(everything, bedtime: rules.bedtime)
            SharedBox.write(almanac)
            DispatchQueue.main.async {
                self.isWritingAlmanac = false
                self.nights = nights
                (WidgetKind.days + [.night]).forEach(Self.refresh)
                if hold != .invalid { UIApplication.shared.endBackgroundTask(hold) }
            }
        }
    }

    private func showCard(mayStart: Bool) {
        guard settings.lockScreenCard, let latest, ReadingLog.isLive(latest.date, now: Date()) else { return }
        let dose = activeDoses(at: Date()).last
        card.show(.init(mgdl: latest.mgdl, rate: rate, date: latest.date, inHalfHour: forecast.map { Int($0.middle[5].rounded()) }, lowHour: forecast?.lowHour, lowAhead: (forecast?.lowHour ?? 0) >= threshold,
                        units: dose?.units, doseStart: dose?.date, doseEnd: dose?.date.addingTimeInterval(Double(settings.rules.doseMinutes) * 60),
                        history: recent.suffix(24).map(\.mgdl)), mayStart: mayStart)
    }

    func appeared() {
        checkNotifications()
        link.resume()
        reload()
        collectInbox()
        refreshForecast()
        publish(mayStart: true)
        refreshAlmanac(force: Date().timeIntervalSince(almanacAt) > 600)
        if personalIsOld(20) { learn() }
        analyse()
        syncHealth()
        coach.reviewIfDue()
        if live { cloud.touch(changed: true); coach.resume() }
    }

    func findNewSensor() { link.findNewSensor() }

    private func checkNotifications() {
        guard live, settings.finishedSetup else { return }
        Task { @MainActor in isMuted = !(await notifier.isAllowed()) }
    }

    /// Asks once; after a refusal iOS only allows the change in its own settings.
    func unmute() {
        Task { @MainActor in
            if await notifier.allow() { isMuted = false } else if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
        }
    }

    // MARK: Doses

    /// The number the wheel and the widgets start on. Near a low it starts from one, so that a usual dose never
    /// stands beside a warning as if it were advice.
    func usualUnits(at now: Date = Date()) -> Int {
        if let r = liveReading(at: now), r.mgdl < 80 || (forecast?.lowHour ?? 0) >= threshold { return 1 }
        let past = (try? database.doses(from: now.addingTimeInterval(-90 * 86400))) ?? []
        return DosePad.clamp(UsualDose.units(at: now, doses: past))
    }

    /// The same number again within a quarter of an hour is more often a second tap than a second dose.
    func looksRepeated(_ units: Int, at date: Date = Date()) -> Dose? { doses.last { $0.units == units && abs(date.timeIntervalSince($0.date)) < 15 * 60 } }

    @discardableResult
    func log(units: Int, at date: Date = Date()) -> Dose {
        let dose = Dose(date: date, units: DosePad.clamp(units), source: .app)
        store(dose)
        withAnimation(.snappy) { justLogged = dose; justRemoved = nil; justTaken = nil }
        return dose
    }

    func store(_ dose: Dose) {
        attempt("save dose") { try database.save(dose) }
        if live, settings.health { HealthLink.save(dose) }
        dosesChanged()
        if live {
            notifier.cancelRiseReminder()
            if waitingMeal() == nil { notifier.cancelLater() }
            notifier.scheduleDoseEnd(dose, rules: settings.rules, latest: latest, rate: rate, forecast: forecast, others: doses)
        }
    }

    func change(_ dose: Dose) {
        notifier.cancelDoseEnd(dose.id)
        store(dose)
    }

    func remove(_ id: UUID) {
        let gone = doses.first { $0.id == id }
        if waitingMeal()?.dose == id { cancelLater() }
        attempt("delete dose") { try database.delete(dose: id) }
        SharedBox.remove(id)
        if live { notifier.cancelDoseEnd(id); if settings.health { HealthLink.remove(id) } }
        withAnimation(.snappy) {
            if justLogged?.id == id { justLogged = nil }
            justRemoved = gone
            justTaken = nil
            dosesChanged()
        }
    }

    func restore() {
        guard let d = justRemoved else { return }
        withAnimation(.snappy) { justRemoved = nil; store(d) }
    }

    func dismissLogged() { withAnimation(.snappy) { justLogged = nil } }
    func dismissRemoved() { withAnimation(.snappy) { justRemoved = nil } }

    private func dosesChanged() {
        reload()
        refreshForecast()
        publish(mayStart: true)
    }

    private func collectInbox() {
        let waiting = SharedBox.inbox()
        guard !waiting.isEmpty else { return }
        for d in waiting {
            attempt("collect dose") { try database.save(d); SharedBox.remove(d.id) }
            if live, settings.health { HealthLink.save(d) }
            if live { notifier.scheduleDoseEnd(d, rules: settings.rules, latest: latest, rate: rate, forecast: forecast, others: doses) }
        }
        reload()
    }

    func open(_ url: URL) {
        if url.isFileURL {
            Task { @MainActor in notice = await importFile(url) }
            return
        }
        switch url.host {
        case SharedBox.dialURL.host: focusDial()
        case "meal": openCamera()
        case SharedBox.insightsURL.host: tab = .insights
        default: break
        }
    }

    // MARK: Apple Health

    func connectHealth() {
        Task { @MainActor in
            do { try await HealthLink.allow(); settings.health = true; syncHealth() } catch { notice = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        }
    }

    /// Readings the app missed while it was closed, and the steps. Quiet when there is nothing.
    private func syncHealth() {
        guard live, settings.health else { return }
        Task { @MainActor in
            if let a = try? await HealthLink.activity() { activity = a }
            if let r = try? await HealthHistory.load(days: 14), let n = try? database.add(r), n > 0 { reload(); refreshForecast(); refreshAlmanac(force: true) }
            analyse()
        }
    }

    // MARK: Sugar

    /// One press. Near a low it also quiets the alarm while the sugar works, and the engine looks again after a quarter of an hour;
    /// far from one it only keeps the grams, so that a warning still to come is not held back.
    func takeSugar(_ grams: Int = Meal.fastGrams) {
        let now = Date(), m = Meal.sugar(grams, at: now)
        attempt("save sugar") { try database.save(m) }
        if live, settings.health { HealthLink.save(m) }
        if let g = liveReading(at: now)?.mgdl, g < 90 || lowIsAhead { engine.treated(at: now); keepEngine() }
        withAnimation(.snappy) { justTaken = m; justLogged = nil; justRemoved = nil }
        reload()
    }

    func undoSugar() {
        guard let m = justTaken else { return }
        withAnimation(.snappy) { justTaken = nil }
        engine.untreated()
        keepEngine()
        delete(meal: m.id)
    }

    func dismissTaken() { withAnimation(.snappy) { justTaken = nil } }
    private func keepEngine() { if let data = try? JSONEncoder().encode(engine) { defaults.set(data, forKey: Key.engine) } }

    // MARK: Meals

    /// Raised to open the camera on the first screen.
    @Published var cameraPulse = 0
    func openCamera() { tab = .now; cameraPulse += 1 }

    var lowIsAhead: Bool { (forecast?.lowHour ?? 0) >= threshold }

    /// A fatty meal whose second part has not come yet.
    func waitingMeal(at now: Date = Date()) -> Meal? {
        guard let m = meals.last(where: { $0.later > 0 && ($0.laterAt ?? .distantPast) > now }) else { return nil }
        // Anything injected since then settles it.
        return doses.contains { $0.id != m.dose && $0.date > m.date.addingTimeInterval(20 * 60) } ? nil : m
    }

    /// A dose already logged around the time of eating, and not yet another meal's.
    func dose(near eaten: Date) -> Dose? {
        doses.filter { d in abs(d.date.timeIntervalSince(eaten)) <= 30 * 60 && !meals.contains { $0.dose == d.id } }.min { abs($0.date.timeIntervalSince(eaten)) < abs($1.date.timeIntervalSince(eaten)) }
    }

    func plan(carbs: Int, fatty: Bool, eaten: Date? = nil, now: Date = Date()) -> MealPlan {
        let live = liveReading(at: now)
        return MealPlan.make(carbs: carbs, fatty: fatty, mgdl: live?.mgdl, lowAhead: live != nil && lowIsAhead, doses: doses, rules: settings.meal, doseMinutes: settings.rules.doseMinutes, now: now, eaten: eaten)
    }

    /// Keeps a meal, and its dose when there is one.
    @discardableResult
    func log(_ guess: MealGuess, carbs: Int, units: Int, later: Int = 0, laterAfter: Int = 0, eaten: Date? = nil) -> UUID {
        let now = Date(), before = units > 0 ? nil : self.dose(near: eaten ?? now), dose = units > 0 ? Dose(date: now, units: DosePad.clamp(units), source: .app) : nil
        let m = Meal(date: eaten ?? now, name: guess.name, carbs: carbs, guessed: guess.carbs, fat: guess.fat, protein: guess.protein, dose: dose?.id ?? before?.id,
                     later: later, laterAt: later > 0 ? now.addingTimeInterval(Double(laterAfter) * 60) : nil)
        attempt("save meal") { try database.save(m) }
        if live, settings.health { HealthLink.save(m) }
        if let dose {
            store(dose)
            withAnimation(.snappy) { justLogged = dose; justRemoved = nil; justTaken = nil }
        } else { reload() }
        if live, later > 0 { notifier.scheduleLater(m, latest: latest, lowAhead: lowIsAhead) }
        analyse()
        if live { cloud.watch("سجّلت وجبة: \(m.name)، \(m.carbs) غ" + (units > 0 ? "، ومعها \(Say.units(units))." : ".")) }
        return m.id
    }

    /// A meal corrected on the chart: its name, carbohydrate or time.
    func change(_ meal: Meal) {
        attempt("save meal") { try database.save(meal) }
        if live, settings.health { HealthLink.save(meal) }
        reload()
        analyse()
    }

    /// A meal without a dose of its own; one logged around the same time belongs to it.
    func keep(_ meal: Meal) {
        var m = meal
        m.dose = m.dose ?? doses.last { abs($0.date.timeIntervalSince(m.date)) < 30 * 60 }?.id
        attempt("save meal") { try database.save(m) }
        if live, settings.health { HealthLink.save(m) }
        reload()
        analyse()
    }

    func delete(meal id: UUID) {
        if waitingMeal()?.id == id { cancelLater() }
        attempt("delete meal") { try database.delete(meal: id) }
        MealPhotos.remove(id)
        if live, settings.health { HealthLink.remove(id) }
        reload()
        analyse()
    }

    func cancelLater() {
        guard var m = waitingMeal() else { return }
        m.later = 0; m.laterAt = nil
        attempt("save meal") { try database.save(m) }
        if live { notifier.cancelLater() }
        reload()
    }

    /// The new ratio goes where the old one stood: one part of the day, or all of it.
    func accept(_ a: RatioAdvice) {
        if let t = a.time { settings.meal.byTime[t.rawValue] = a.new } else { settings.meal.ratio = a.new }
        advice = nil
    }

    func focusDial() {
        tab = .now
        dialPulse += 1
    }

    private func answered(_ answer: Notifier.Answer) {
        switch answer {
        case .openDial: focusDial()
        case .remindLater: engine.askAgain(); notifier.remindRise()
        case .treated: engine.treated(at: Date())
        case .sugar: takeSugar(); return
        }
        if let data = try? JSONEncoder().encode(engine) { defaults.set(data, forKey: Key.engine) }
    }

    // MARK: Learning and analysis

    private func personalIsOld(_ hours: Double) -> Bool { personal.map { Date().timeIntervalSince($0.trainedAt) > hours * 3600 } ?? true }

    /// Relearns from the last two months. Runs beside everything else; alerts keep using what was learned before.
    func learn() {
        guard !isLearning, let history = try? database.readings(from: Date().addingTimeInterval(-60 * 86400)), history.count > 2 * 288,
              let doses = try? database.doses(from: Date().addingTimeInterval(-61 * 86400)) else { return }
        isLearning = true
        let caution = settings.caution, now = Date()
        let hold = live ? UIApplication.shared.beginBackgroundTask(withName: "learn") : .invalid
        DispatchQueue.global(qos: .utility).async {
            let learned = Trainer.train(readings: history, doses: doses, caution: caution, now: now)
            DispatchQueue.main.async {
                self.isLearning = false
                if let learned {
                    self.personal = learned
                    if let data = try? JSONEncoder().encode(learned) { self.defaults.set(data, forKey: Key.personal) }
                    self.refreshForecast()
                }
                if hold != .invalid { UIApplication.shared.endBackgroundTask(hold) }
            }
        }
    }

    #if DEBUG
    func pretendMuted() { isMuted = true }

    func importedForPictures() { reload() }

    /// For the pictures: invented steps.
    func pretendSteps(_ a: StepLog) { settings.health = true; activity = a }

    /// For the pictures: the general forecast with an invented report, without waiting for the learning.
    func pretendLearned() {
        let n = PersonalModel.featureCount, zero = [Double](repeating: 0, count: n), one = [Double](repeating: 1, count: Forecaster.steps)
        personal = PersonalModel(soon: zero, hour: zero, path: Array(repeating: zero, count: Forecaster.steps), spreadDown: one, spreadUp: one, threshold: 0.3, trainedAt: Date(), days: 45,
                                 report: .init(lows: 11, warned: 10, medianLead: 25, extraPerDay: 0.7, testDays: 13.5, missBefore: 18, missAfter: 15))
        refreshForecast()
    }
    #endif

    func analyse() {
        guard !isAnalysing else { return }
        let now = Date()
        guard let everything = try? database.readings(from: now.addingTimeInterval(-400 * 86400)), !everything.isEmpty,
              let readings = try? database.readings(from: now.addingTimeInterval(-400 * 86400), honest: true) else { report = nil; return }
        let judged = (try? database.judgements()) ?? [], expected = expected
        let doses = (try? database.doses(from: now.addingTimeInterval(-61 * 86400))) ?? []
        let labs = (try? database.labs()) ?? [], rules = settings.rules, meals = meals, mealRules = settings.meal, activity = activity
        isAnalysing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let sugar = meals.filter(\.isFast).map(\.date)
            // One he has called real is as settled as one treated with sugar.
            let report = InsightReport.make(readings: readings, everything: everything, doses: doses, labs: labs, rules: rules, sugar: sugar + judged.filter { !$0.isPressed }.map(\.start), now: now)
            let month = everything.filter { $0.date > now.addingTimeInterval(-30 * 86400) }
            let lows = LowSpell.all(month, sugar: sugar, judged: judged, now: now), below = Stats(month.filter { $0.date > now.addingTimeInterval(-14 * 86400) }).below
            let misses = Expected.misses(expected, readings: everything.filter { $0.date > now.addingTimeInterval(-61 * 86400) })
            // Meals against the doses of the last two months; a ratio is judged on the last 45 days, since it moves with time.
            let results = MealResult.all(meals: meals, doses: doses, readings: readings.filter { $0.date > now.addingTimeInterval(-93 * 86400) })
            let advice = RatioAdvice.make(results: results.filter { $0.meal.date > now.addingTimeInterval(-45 * 86400) }, rules: mealRules)
            let moved = activity.findings(outcomes: report.outcomes, readings: readings, now: now)
            let habits = MealHabit.all(meals, results: results)
            DispatchQueue.main.async { self.lows = lows; self.rawBelow = below; self.misses = misses; self.habits = habits
                self.activityFindings = moved; self.report = report; self.mealResults = results; self.advice = advice; self.isAnalysing = false }
        }
    }

    // MARK: Sorting the lows

    /// His word on some lows; nil takes it back. Statistics only: the chart, the alerts and the learning keep every reading.
    func judge(_ some: [LowSpell], pressed: Bool?) {
        attempt("judge lows") {
            for l in some { if let pressed { try database.save(Judgement(start: l.start, end: l.end, isPressed: pressed)) } else { try database.forget(low: l.start) } }
        }
        let starts = Set(some.map(\.start))
        withAnimation(.snappy) { for i in lows.indices where starts.contains(lows[i].start) { lows[i].isPressed = pressed } }
        reload()
        analyse()
        refreshAlmanac(force: true)
        if live { cloud.touch(changed: true) }
    }

    /// The low that began around so many minutes ago.
    func low(minutesAgo m: Int, now: Date = Date()) -> LowSpell? {
        let t = now.addingTimeInterval(-Double(m) * 60)
        return lows.filter { abs($0.start.timeIntervalSince(t)) <= 45 * 60 }.min { abs($0.start.timeIntervalSince(t)) < abs($1.start.timeIntervalSince(t)) }
    }

    /// New forecasts from Claude.
    func keep(_ some: [Expected]) {
        guard !some.isEmpty else { return }
        attempt("save forecasts") { for e in some { try database.save(e) } }
        expected = (try? database.expected(from: Date().addingTimeInterval(-60 * 86400))) ?? expected
    }

    /// The one still worth drawing: from the last two hours and a half.
    func openForecast(now: Date) -> Expected? { expected.last.flatMap { now.timeIntervalSince($0.date) < 150 * 60 ? $0 : nil } }

    // MARK: History

    @discardableResult
    func importHistory(_ readings: [GlucoseReading], doses: [Dose] = []) throws -> (readings: Int, doses: Int) {
        let r = try database.add(readings), d = try database.importDoses(doses)
        reload()
        refreshForecast()
        analyse()
        learn()
        refreshAlmanac(force: true)
        return (r, d)
    }

    /// A Clarity export, picked in the settings or opened from another app. Says what it brought.
    @MainActor func importFile(_ url: URL) async -> String {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer {
            if isOpen { url.stopAccessingSecurityScopedResource() }
            // iOS hands an opened file over as a copy, which has done its work.
            if url.pathComponents.contains("Inbox") { try? FileManager.default.removeItem(at: url) }
        }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let c = try await Task.detached(priority: .userInitiated) { try ClarityFile.parse(text) }.value
            let added = try importHistory(c.readings, doses: c.doses)
            guard added.readings + added.doses > 0 else { return "كل ما في الملف موجود عندك." }
            return "أُضيفت " + [added.readings > 0 ? Say.readings(added.readings) : nil, added.doses > 0 ? Say.doses(added.doses) : nil].compactMap { $0 }.joined(separator: " و") + ". أتعلم منها الآن."
        } catch { return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }

    func add(_ lab: Database.Lab) { attempt("save lab") { try database.save(lab) }; analyse(); refreshAlmanac(force: true) }
    func delete(lab: Database.Lab) { attempt("delete lab") { try database.delete(lab: lab.date) }; analyse(); refreshAlmanac(force: true) }

    /// A copy of everything, for a doctor or another program.
    func exportFile() throws -> URL {
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        var text = "time,type,value,rate\n"
        for r in try database.readings(from: Date(timeIntervalSince1970: 0)) { text += "\(iso.string(from: r.date)),glucose,\(r.mgdl),\(r.rate.map { String(format: "%.1f", $0) } ?? "")\n" }
        for d in try database.doses(from: Date(timeIntervalSince1970: 0)) { text += "\(iso.string(from: d.date)),rapid_insulin,\(d.units),\n" }
        for m in try database.meals(from: Date(timeIntervalSince1970: 0)) { text += "\(iso.string(from: m.date)),meal_carbs,\(m.carbs),\n" }
        for l in try database.labs() { text += "\(iso.string(from: l.date)),lab_a1c,\(l.a1c),\n" }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sukkari.csv")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func settingsChanged(from old: AppSettings) {
        settings.save(defaults)
        guard live else { return }
        if settings.lockScreenCard != old.lockScreenCard, !settings.lockScreenCard { card.hide() }
        if settings.rules.doseMinutes != old.rules.doseMinutes || settings.rules.doseLeadMinutes != old.rules.doseLeadMinutes || settings.lockScreenCard != old.lockScreenCard {
            publish(mayStart: true)
        }
        if settings.meal != old.meal { analyse() }
        if settings.rules.bedtime != old.rules.bedtime { refreshAlmanac(force: true) }
        if settings.caution != old.caution { learn() }
    }
}
