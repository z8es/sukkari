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
    case camera

    enum Setting: String, CaseIterable {
        case ratio, ratioMorning = "ratio_morning", ratioMidday = "ratio_midday", ratioEvening = "ratio_evening", ratioNight = "ratio_night"
        case drop = "mgdl_per_unit", target, mostUnits = "most_units_per_meal", nowShare = "fatty_meal_percent_now", laterAfter = "fatty_meal_rest_after_minutes"
        case doseMinutes = "dose_works_minutes", doseLead = "dose_end_notice_minutes", high = "high_from_mgdl"
        case warnsOnRise = "warn_on_rise", warnsOnFall = "warn_on_fall", warnsOnHigh = "warn_when_high_for_an_hour", nightCheck = "bedtime_check", dailyReview = "daily_review", lockCard = "lock_screen_card"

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
            }
        }

        func say(_ v: Double) -> String {
            switch self {
            case .ratio, .ratioMorning, .ratioMidday, .ratioEvening, .ratioNight: return v == 0 ? "مثل باقي اليوم" : "وحدة لكل \(Say.decimal(v)) غ"
            case .drop, .target, .high: return Say.decimal(v)
            case .mostUnits: return Say.units(Int(v))
            case .nowShare: return "\(Int(v))%"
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
            }
        }
    }

    /// Anything outside its bounds is not an action at all.
    init?(name: String, json: String) {
        guard let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        func text(_ k: String) -> String? { (d[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
        func number(_ k: String, _ r: ClosedRange<Double>) -> Double? { (d[k] as? NSNumber)?.doubleValue.nilUnless(in: r) }
        func whole(_ k: String, _ r: ClosedRange<Double>) -> Int? { number(k, r).map { Int($0.rounded()) } }
        let ago = whole("minutes_ago", 0...1440) ?? 0
        switch name {
        case "remember": guard let t = text("text"), !t.isEmpty else { return nil }; self = .remember(String(t.prefix(300)))
        case "forget": guard let n = whole("number", 1...500) else { return nil }; self = .forget(n)
        case "remind": guard let t = text("text"), !t.isEmpty, let m = whole("in_minutes", 1...1440) else { return nil }; self = .remind(String(t.prefix(200)), minutes: m)
        case "log_dose": guard let u = whole("units", 1...40) else { return nil }; self = .logDose(units: u, minutesAgo: ago)
        case "delete_dose": guard let i = text("id"), !i.isEmpty else { return nil }; self = .deleteDose(i)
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
            tool("log_meal", "Prepare logging a meal he describes, with your estimate in grams. He confirms with a touch.", ["name": text, "carbs": number, "fat": number, "protein": number, "minutes_ago": number], ["name", "carbs"]),
            tool("change_setting", "Prepare a change to one setting. He confirms with a touch. Switches take 1 or 0; a ratio is grams of carbohydrate per unit.", ["setting": ["type": "string", "enum": Setting.allCases.map(\.rawValue)] as [String: Any], "value": number], ["setting", "value"]),
            tool("open_camera", "Open the small camera to photograph a meal.", [:], [])
        ]
    }()
}

private extension Double {
    func nilUnless(in r: ClosedRange<Double>) -> Double? { r.contains(self) ? self : nil }
}
