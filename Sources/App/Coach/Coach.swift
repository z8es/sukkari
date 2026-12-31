import Foundation
import UIKit

/// Claude inside the app: answers about this person's own numbers, and one short review a day.
/// The alerts never depend on it. They are worked out on the phone, with or without internet.
final class Coach: ObservableObject {
    @Published private(set) var lines: [Database.ChatLine] = []
    @Published private(set) var writing = ""
    @Published private(set) var isBusy = false
    @Published private(set) var problem: String?
    @Published private(set) var hasKey: Bool

    static let keyName = "claude"
    private unowned let model: AppModel
    private var job: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private enum Key { static let reviewed = "coach.reviewed", tries = "coach.tries" }

    init(model: AppModel) {
        self.model = model
        hasKey = Keychain.read(Self.keyName) != nil
        lines = (try? model.database.chat()) ?? []
    }

    func setKey(_ key: String?) {
        let clean = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.write(clean, for: Self.keyName)
        hasKey = Keychain.read(Self.keyName) != nil
        problem = nil
    }

    #if DEBUG
    /// For the pictures of the conversation: the simulator has no keychain.
    func pretendKey() { hasKey = true }
    #endif

    static func looksLikeKey(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("sk-ant-") && t.count > 30 && !t.contains(where: \.isWhitespace)
    }

    func ask(_ question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isBusy else { return }
        guard let key = Keychain.read(Self.keyName) else { hasKey = false; return }
        add(q, fromUser: true)
        // The talk so far, starting with something the person said, as the API asks.
        var talk = lines.suffix(12).map { ClaudeClient.Message(role: $0.fromUser ? .user : .assistant, content: $0.text) }
        while let first = talk.first, first.role == .assistant { talk.removeFirst() }
        run(key, talk, notify: false)
    }

    func stop() { job?.cancel() }

    func clear() {
        stop()
        try? model.database.clearChat()
        lines = []
        problem = nil
    }

    /// Once a day after nine in the morning, when a key is set.
    func reviewIfDue(now: Date = Date()) {
        guard model.settings.dailyReview, hasKey, !isBusy, Calendar.current.component(.hour, from: now) >= 9,
              let key = Keychain.read(Self.keyName), model.recent.count > 100 else { return }
        let today = Calendar.current.startOfDay(for: now)
        guard (defaults.object(forKey: Key.reviewed) as? Date ?? .distantPast) < today else { return }
        let tries = defaults.object(forKey: Key.tries) as? [Double] ?? [0, 0] // day, count
        let count = tries[0] == today.timeIntervalSince1970 ? tries[1] : 0
        guard count < 3 else { return }
        defaults.set([today.timeIntervalSince1970, count + 1], forKey: Key.tries)
        run(key, [.init(role: .user, content: "اكتب مراجعة اليوم: ما حدث منذ صباح أمس وليلة البارحة، وأهم شيء واحد أنتبه له اليوم. ثلاث جمل قصيرة على الأكثر.")], notify: true)
    }

    private func run(_ key: String, _ talk: [ClaudeClient.Message], notify: Bool) {
        isBusy = true
        problem = nil
        writing = ""
        let system = CoachBrief.system + "\n\n<data>\n" + CoachBrief.data(model) + "\n</data>"
        let hold = UIApplication.shared.beginBackgroundTask(withName: "coach") { [weak self] in self?.job?.cancel() }
        job = Task { @MainActor [weak self] in
            defer { UIApplication.shared.endBackgroundTask(hold) }
            do {
                for try await event in ClaudeClient(key: key).send(system: system, messages: talk, timeout: notify ? 28 : 120) {
                    guard let self else { return }
                    switch event {
                    case .text(let t): self.writing += t
                    case .cost(let c): self.spend(c)
                    }
                }
                guard let self else { return }
                let text = self.writing.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    self.add(text, fromUser: false)
                    if notify {
                        self.defaults.set(Calendar.current.startOfDay(for: Date()), forKey: Key.reviewed)
                        self.model.notifier.note(title: "مراجعة Claude لليوم", body: String(text.prefix(220)))
                    }
                }
            } catch is CancellationError {
                self?.keepPartial()
            } catch {
                self?.keepPartial()
                if !notify { self?.problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
            }
            self?.writing = ""
            self?.isBusy = false
        }
    }

    private func keepPartial() {
        let text = writing.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 40 { add(text + " …", fromUser: false) }
    }

    private func add(_ text: String, fromUser: Bool) {
        let line = Database.ChatLine(id: UUID().uuidString, date: Date(), fromUser: fromUser, text: text)
        try? model.database.save(line)
        lines.append(line)
    }

    private static var month: String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }

    private func spend(_ dollars: Double) { model.settings.monthlySpend = [Self.month: (model.settings.monthlySpend[Self.month] ?? 0) + dollars] }
    var spentThisMonth: Double { model.settings.monthlySpend[Self.month] ?? 0 }
}

/// What Claude is told: who it is helping, where the line is, and the numbers.
enum CoachBrief {
    /// A few words about the owner, such as which insulin. They are packed into the owner's own build, never into the code.
    private static let owner = Bundle.main.url(forResource: "owner", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    static let system = """
    You are Claude, working inside «سكري», one person's private iPhone app. Its owner has diabetes and wears a Dexcom G7. \(owner) He logs only his rapid-acting doses, and a logged dose usually means a meal. The app itself warns him about lows and fast changes; you explain, find patterns and prepare him for his doctor.

    How to answer:
    - Arabic only, plain and short, right to left: start every line with an Arabic word. Lead with the answer. Two to five sentences unless he asks for more. A short list with "- " is fine; no headings, tables or other markdown.
    - Use only the numbers in <data>. Give the figure you rely on and how many days or events it comes from. If the data cannot answer, say so. Two things happening together is not proof that one caused the other; say "يتزامن" rather than "بسبب" unless it is clear.
    - Times in <data> are his local time. Glucose is in mg/dL.

    Where the line is:
    - Never give or confirm an insulin dose, a correction, a ratio, a sensitivity factor or a change to basal insulin, even if he asks directly, gives you the formula or says his doctor agreed. Say that this one is for his doctor, and offer the exact figures to show the doctor.
    - You may talk about timing, food, activity, sensor behaviour and patterns, as things to notice or raise with the doctor.
    - If the latest reading is under 70 or he describes symptoms of a low, that comes first: fast sugar now according to his plan, recheck in 15 minutes, and only then anything else. If he cannot swallow, is confused or alone and getting worse, or has high glucose with vomiting, heavy breathing or ketones: call 997 now.
    - Sensor readings run some minutes behind blood. When symptoms and sensor disagree, a finger stick decides.
    - His time below 70 matters more than a lower average. Never praise a low average that comes with lows, and never encourage eating less, skipping meals or chasing a lower number.
    - The expected A1c is an estimate; the lab result decides. GMI is a different number, the one Clarity prints, and it reads higher than the lab when the average is low. Never call it A1c.
    """

    private static func r(_ x: Double, _ places: Double = 10) -> Double { (x * places).rounded() / places }

    static func data(_ m: AppModel, now: Date = Date()) -> String {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "EEE yyyy-MM-dd HH:mm"
        let short = DateFormatter()
        short.locale = clock.locale
        short.dateFormat = "MM-dd HH:mm"
        var d: [String: Any] = ["now": clock.string(from: now), "dose_works_minutes": m.settings.rules.doseMinutes]
        if let l = m.latest {
            var latest: [String: Any] = ["mgdl": l.mgdl, "minutes_ago": Int(now.timeIntervalSince(l.date) / 60)]
            if let rate = m.rate { latest["per_minute"] = r(rate) }
            if let f = m.forecast, ReadingLog.isLive(l.date, now: now) {
                latest["expected_in_30_min"] = Int(f.middle[5])
                latest["expected_in_60_min"] = Int(f.middle[11])
                latest["chance_of_low_within_hour"] = r(f.lowHour, 100)
            }
            d["latest"] = latest
        }
        // Every 15 minutes is enough to see the shape of a day.
        var last = Date.distantPast
        d["last_26_hours"] = m.recent.compactMap { x -> String? in
            guard x.date.timeIntervalSince(last) >= 14 * 60 else { return nil }
            last = x.date
            return "\(short.string(from: x.date)) \(x.mgdl)"
        }
        if let doses = try? m.database.doses(from: now.addingTimeInterval(-7 * 86400)) { d["rapid_doses_7_days"] = doses.map { "\(short.string(from: $0.date)) \($0.units)u" } }
        if let alerts = try? m.database.alerts(from: now.addingTimeInterval(-3 * 86400)) { d["alerts_3_days"] = alerts.prefix(40).map { "\(short.string(from: $0.date)) \($0.kind) \($0.mgdl.map(String.init) ?? "")" } }
        if let rep = m.report {
            func stats(_ s: Stats) -> [String: Any] {
                ["days": r(s.days), "mean": Int(s.mean), "below_54_pct": r(s.veryLow * 100), "below_70_pct": r(s.below * 100), "in_range_pct": r(s.inRange * 100), "above_180_pct": r(s.above * 100), "cv_pct": r(s.cv * 100)]
            }
            d["periods"] = Dictionary(uniqueKeysWithValues: rep.periods.map { ("\($0.key)_days", stats($0.value)) })
            d["two_weeks_before"] = stats(rep.before14)
            if let a = rep.a1c { d["expected_a1c"] = ["percent": r(a.value), "sensor_only": r(a.sensorOnly), "lab_results_used": a.labs, "days_of_data": Int(a.days), "gmi_as_clarity_prints_it": r(a.gmi)] as [String: Any] }
            d["typical_day_30_days"] = rep.day.filter { $0.minute % 60 == 0 }.map { "\($0.minute / 60)h median \(Int($0.p50)) (\(Int($0.p5))-\(Int($0.p95)))" }
            let groups = Dictionary(grouping: rep.outcomes.filter { $0.dose.units >= 4 }, by: \.time)
            d["after_doses_of_4u_or_more_60_days"] = groups.map { k, v in
                ["time": "\(k)", "count": v.count, "median_rise": Int(quantile(v.map(\.rise), 0.5)), "median_peak": Int(quantile(v.map(\.peak), 0.5)), "median_minutes_to_peak": Int(quantile(v.map { Double($0.minutesToPeak) }, 0.5)), "went_low_pct": Int(100 * Double(v.filter(\.wentLow).count) / Double(v.count))] as [String: Any]
            }
            d["findings"] = rep.insights.map { "\($0.title): \($0.detail)" }
        }
        if let labs = try? m.database.labs(), !labs.isEmpty { d["lab_a1c"] = labs.prefix(6).map { "\(clock.string(from: $0.date).prefix(14)) \($0.a1c)" } }
        guard JSONSerialization.isValidJSONObject(d), let json = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]), let text = String(data: json, encoding: .utf8) else { return "{}" }
        return text
    }
}
