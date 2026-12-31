import Foundation

/// What Claude may do in the app when asked. Notes and reminders happen at once; doses, meals and settings wait for a touch.
enum CoachAction: Equatable {
    case remember(String)
    case forget(Int)
    case remind(String, minutes: Int)
    case logDose(units: Int, minutesAgo: Int)
    case deleteDose(String)
    case logMeal(name: String, carbs: Int, fat: Int, protein: Int, minutesAgo: Int)
    case set(Setting, Double)
    case changeDose(String, units: Int?, minutesAgo: Int?)
    case changeMeal(String, name: String?, carbs: Int?, minutesAgo: Int?)
    case deleteMeal(String)
    case logSugar(grams: Int, minutesAgo: Int)
    case judgeLow(minutesAgo: Int, pressed: Bool)
    case camera

    enum Setting: String, CaseIterable {
        case ratio, ratioMorning = "ratio_morning", ratioMidday = "ratio_midday", ratioEvening = "ratio_evening", ratioNight = "ratio_night"
        case drop = "mgdl_per_unit", target, mostUnits = "most_units_per_meal", nowShare = "fatty_meal_percent_now", laterAfter = "fatty_meal_rest_after_minutes"
        case doseMinutes = "dose_works_minutes", doseLead = "dose_end_notice_minutes", high = "high_from_mgdl"
        case warnsOnRise = "warn_on_rise", warnsOnFall = "warn_on_fall", warnsOnHigh = "warn_when_high_for_an_hour", nightCheck = "bedtime_check", dailyReview = "daily_review", lockCard = "lock_screen_card"
        case bedtime = "bedtime_minutes_after_midnight", caution = "low_warning_caution", loud = "loud_low_alarm", warnsBeforeLow = "warn_before_low"

        var bounds: ClosedRange<Double> {
            switch self {
            case .ratio: return 2...60
            case .ratioMorning, .ratioMidday, .ratioEvening, .ratioNight: return 0...60 // 0: the same as the rest of the day
            case .drop: return 5...250
            case .target: return 90...160
            case .mostUnits: return 1...40
            case .nowShare: return 30...100
            case .laterAfter: return 30...240
            case .doseMinutes: return 120...300
            case .doseLead: return 5...30
            case .high: return 160...250
            case .bedtime: return 0...1439
            case .caution, .loud: return 0...2
            default: return 0...1
            }
        }

        var label: String {
            switch self {
            case .ratio: return "المعامل"
            case .ratioMorning: return "معامل \(MealTime.morning.label)"
            case .ratioMidday: return "معامل \(MealTime.midday.label)"
            case .ratioEvening: return "معامل \(MealTime.evening.label)"
            case .ratioNight: return "معامل \(MealTime.night.label)"
            case .drop: return "نزول السكر لكل وحدة"
            case .target: return "الهدف"
            case .mostUnits: return "أعلى جرعة وجبة"
            case .nowShare: return "الجزء الأول للدهنية"
            case .laterAfter: return "وقت الجزء الثاني"
            case .doseMinutes: return "مدة عمل الجرعة"
            case .doseLead: return "التنبيه قبل نهاية الجرعة"
            case .high: return "المرتفع يبدأ من"
            case .warnsOnRise: return "تنبيه الارتفاع"
            case .warnsOnFall: return "تنبيه النزول السريع"
            case .warnsOnHigh: return "تنبيه البقاء مرتفعاً"
            case .nightCheck: return "فحص قبل النوم"
            case .dailyReview: return "المراجعة اليومية"
            case .lockCard: return "بطاقة شاشة القفل"
            case .bedtime: return "وقت النوم"
            case .caution: return "تنبيه ما قبل الهبوط"
            case .loud: return "المنبه الذي يتجاوز الصامت"
            case .warnsBeforeLow: return "التنبيه قبل الهبوط"
            }
        }

        func say(_ v: Double) -> String {
            switch self {
            case .ratio, .ratioMorning, .ratioMidday, .ratioEvening, .ratioNight: return v == 0 ? "مثل باقي اليوم" : "وحدة لكل \(Say.decimal(v)) غ"
            case .drop, .target, .high: return Say.decimal(v)
            case .mostUnits: return Say.units(Int(v))
            case .nowShare: return "\(Int(v))%"
            case .bedtime: return Say.clock(minute: Self.bed(v))
            case .caution: return Self.careful[Int(v)].label
            case .loud: return Self.louds[Int(v)].label
            case .laterAfter, .doseMinutes, .doseLead: return Say.duration(minutes: Int(v))
            default: return v >= 0.5 ? "تشغيل" : "إيقاف"
            }
        }

        func put(_ v: Double, in s: inout AppSettings) {
            let on = v >= 0.5
            switch self {
            case .ratio: s.meal.ratio = v
            case .ratioMorning: s.meal.byTime[0] = v
            case .ratioMidday: s.meal.byTime[1] = v
            case .ratioEvening: s.meal.byTime[2] = v
            case .ratioNight: s.meal.byTime[3] = v
            case .drop: s.meal.drop = v
            case .target: s.meal.target = Int(v)
            case .mostUnits: s.meal.mostUnits = Int(v)
            case .nowShare: s.meal.nowShare = Int(v)
            case .laterAfter: s.meal.laterAfter = Int(v)
            case .doseMinutes: s.rules.doseMinutes = Int((v / 30).rounded()) * 30
            case .doseLead: s.rules.doseLeadMinutes = Int((v / 5).rounded()) * 5
            case .high: s.rules.high = [160, 180, 200, 220, 250].min { abs(Double($0) - v) < abs(Double($1) - v) }!
            case .warnsOnRise: s.rules.warnsOnRise = on
            case .warnsOnFall: s.rules.warnsOnFall = on
            case .warnsOnHigh: s.rules.warnsOnHigh = on
            case .nightCheck: s.rules.nightCheck = on
            case .dailyReview: s.dailyReview = on
            case .lockCard: s.lockScreenCard = on
            case .bedtime: s.rules.bedtime = Self.bed(v)
            case .caution: s.caution = Self.careful[Int(v)]
            case .loud: s.loud = Self.louds[Int(v)]
            case .warnsBeforeLow: s.rules.warnsBeforeLow = on
            }
        }

        private static let careful: [Trainer.Caution] = [.calm, .balanced, .careful], louds: [LoudAlarm.Mode] = [.off, .night, .always]
        /// The night check was tested from nine in the evening to four in the morning, on the half hour.
        private static func bed(_ v: Double) -> Int {
            let m = Int((v / 30).rounded()) * 30 % 1440
            return m <= 240 || m >= 1260 ? m : m < 750 ? 240 : 1260
        }
    }

    /// Anything outside its bounds is not an action at all.
    init?(name: String, json: String) {
        guard let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        func text(_ k: String) -> String? { (d[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
        func number(_ k: String, _ r: ClosedRange<Double>) -> Double? { (d[k] as? NSNumber)?.doubleValue.nilUnless(in: r) }
        func whole(_ k: String, _ r: ClosedRange<Double>) -> Int? { number(k, r).map { Int($0.rounded()) } }
        let ago = whole("minutes_ago", 0...1440) ?? 0
        func id() -> String? { text("id").flatMap { $0.count >= 6 ? $0 : nil } }
        switch name {
        case "remember": guard let t = text("text"), !t.isEmpty else { return nil }; self = .remember(String(t.prefix(300)))
        case "forget": guard let n = whole("number", 1...500) else { return nil }; self = .forget(n)
        case "remind": guard let t = text("text"), !t.isEmpty, let m = whole("in_minutes", 1...1440) else { return nil }; self = .remind(String(t.prefix(200)), minutes: m)
        case "log_dose": guard let u = whole("units", 1...40) else { return nil }; self = .logDose(units: u, minutesAgo: ago)
        case "delete_dose": guard let i = id() else { return nil }; self = .deleteDose(i)
        case "change_dose":
            guard let i = id(), d["units"] != nil || d["minutes_ago"] != nil else { return nil }
            if d["units"] != nil, whole("units", 1...40) == nil { return nil }
            self = .changeDose(i, units: whole("units", 1...40), minutesAgo: whole("minutes_ago", 0...1440))
        case "change_meal":
            guard let i = id(), d.count > 1 else { return nil }
            self = .changeMeal(i, name: text("name").map { String($0.prefix(60)) }, carbs: whole("carbs", 0...300), minutesAgo: whole("minutes_ago", 0...1440))
        case "delete_meal": guard let i = id() else { return nil }; self = .deleteMeal(i)
        case "judge_low":
            guard let m = whole("minutes_ago", 0...43200), let p = whole("pressed", 0...1) else { return nil }
            self = .judgeLow(minutesAgo: m, pressed: p == 1)
        case "log_sugar": self = .logSugar(grams: whole("grams", 1...60) ?? Meal.fastGrams, minutesAgo: ago)
        case "log_meal":
            guard let n = text("name"), !n.isEmpty, let c = whole("carbs", 0...300) else { return nil }
            self = .logMeal(name: String(n.prefix(60)), carbs: c, fat: whole("fat", 0...200) ?? 0, protein: whole("protein", 0...200) ?? 0, minutesAgo: ago)
        case "change_setting":
            guard let s = text("setting").flatMap(Setting.init), let v = number("value", s.bounds) else { return nil }
            self = .set(s, v)
        case "open_camera": self = .camera
        default: return nil
        }
    }

    var waits: Bool {
        switch self { case .remember, .forget, .remind, .camera: return false; default: return true }
    }

    /// What the button will do, or what was done.
    var words: String {
        switch self {
        case .remember(let t): return "حفظت: \(t)"
        case .forget: return "حذفت الملاحظة"
        case .remind(let t, let m): return "أذكّرك بعد \(Say.duration(minutes: m)): \(t)"
        case .logDose(let u, let m): return "تسجيل \(Say.units(u))" + (m > 0 ? " قبل \(Say.duration(minutes: m))" : " الآن")
        case .deleteDose: return "حذف الجرعة"
        case .changeDose(_, let u, let m): return "تعديل الجرعة إلى " + [u.map { Say.units($0) }, m.map { "قبل \(Say.duration(minutes: $0))" }].compactMap { $0 }.joined(separator: "، ")
        case .changeMeal(_, let n, let c, let m): return "تعديل الوجبة إلى " + [n, c.map { "\($0) غ كارب" }, m.map { "قبل \(Say.duration(minutes: $0))" }].compactMap { $0 }.joined(separator: "، ")
        case .deleteMeal: return "حذف الوجبة"
        case .judgeLow(let m, let p): return "اعتبار هبوط قبل \(Say.duration(minutes: m)) " + (p ? "ضغطاً على الحساس" : "حقيقياً")
        case .logSugar(let g, let m): return "تسجيل \(g) غ كارب سريع" + (m > 0 ? " قبل \(Say.duration(minutes: m))" : "")
        case .logMeal(let n, let c, _, _, _): return "تسجيل وجبة \(n)، \(c) غ كارب"
        case .set(let s, let v): return "\(s.label): \(s.say(v))"
        case .camera: return "فتح الكاميرا"
        }
    }

    static let tools: [[String: Any]] = {
        func tool(_ name: String, _ about: String, _ p: [String: Any], _ needs: [String]) -> [String: Any] {
            ["name": name, "description": about, "input_schema": ["type": "object", "properties": p, "required": needs, "additionalProperties": false] as [String: Any]]
        }
        let text = ["type": "string"], number = ["type": "number"]
        return [
            tool("remember", "Keep a lasting fact about his food, habits or how his glucose behaves, in one short Arabic sentence. Use it when he tells you one or asks you to remember.", ["text": text], ["text"]),
            tool("forget", "Delete a kept note by its number in <data>.", ["number": number], ["number"]),
            tool("remind", "A notification after some minutes.", ["text": text, "in_minutes": number], ["text", "in_minutes"]),
            tool("log_dose", "Prepare logging a rapid dose he says he took. He confirms with a touch.", ["units": number, "minutes_ago": number], ["units"]),
            tool("delete_dose", "Prepare deleting a logged dose by its id in <data>. He confirms with a touch.", ["id": text], ["id"]),
            tool("change_dose", "Prepare correcting a logged dose by its id: its units, its time, or both. He confirms with a touch.", ["id": text, "units": number, "minutes_ago": number], ["id"]),
            tool("change_meal", "Prepare correcting a meal by its id. He confirms with a touch.", ["id": text, "name": text, "carbs": number, "minutes_ago": number], ["id"]),
            tool("delete_meal", "Prepare deleting a meal by its id. He confirms with a touch.", ["id": text], ["id"]),
            tool("judge_low", "Prepare marking one past low, by how many minutes ago it began, as pressure on the sensor (pressed 1) or real (0), only when he says so. Pressed ones leave the statistics; alerts never change. He confirms with a touch.", ["minutes_ago": number, "pressed": number], ["minutes_ago", "pressed"]),
            tool("log_sugar", "Prepare logging fast sugar taken against a low; 15 g unless he says otherwise.", ["grams": number, "minutes_ago": number], []),
            tool("log_meal", "Prepare logging a meal he describes, with your estimate in grams. He confirms with a touch.", ["name": text, "carbs": number, "fat": number, "protein": number, "minutes_ago": number], ["name", "carbs"]),
            tool("change_setting", "Prepare a change to one setting. He confirms with a touch. Switches take 1 or 0; a ratio is grams of carbohydrate per unit; caution is 0 calm, 1 balanced, 2 careful; the loud alarm 0 off, 1 night, 2 always.", ["setting": ["type": "string", "enum": Setting.allCases.map(\.rawValue)] as [String: Any], "value": number], ["setting", "value"]),
            tool("open_camera", "Open the small camera to photograph a meal.", [:], [])
        ]
    }()
}

private extension Double {
    func nilUnless(in r: ClosedRange<Double>) -> Double? { r.contains(self) ? self : nil }
}
