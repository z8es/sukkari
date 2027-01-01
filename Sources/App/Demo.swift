#if DEBUG
import Foundation

/// Invented history for pictures and tests of the screens. Never part of the release build.
enum Demo {
    static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains("-" + flag) }
    static var section: Int? {
        let a = ProcessInfo.processInfo.arguments
        return a.firstIndex(of: "-scroll").flatMap { $0 + 1 < a.count ? Int(a[$0 + 1]) : nil }
    }

    static func model() -> AppModel {
        let defaults = UserDefaults(suiteName: "demo")!
        defaults.removePersistentDomain(forName: "demo")
        var s = AppSettings()
        s.finishedSetup = !has("setup")
        s.save(defaults)
        defaults.set("DXCM00", forKey: "sensorID")
        let db = try! Database(url: nil)
        let h = history(now: Date(), falling: has("falling"))
        try! db.add(h.readings)
        _ = try! db.importDoses(h.doses)
        if has("chat") {
            try! db.save(Database.ChatLine(id: "1", date: Date().addingTimeInterval(-120), fromUser: true, text: "كيف كانت ليلتي؟"))
            try! db.save(Database.ChatLine(id: "2", date: Date().addingTimeInterval(-60), fromUser: false, text: "ليلتك كانت مستقرة في أغلبها بين 88 و131. نزلت مرة واحدة إلى 67 قرب 4:10 ص وعدت فوق 80 خلال 20 دقيقة.\n\nالنزول جاء بعد جرعتين متقاربتين، 8 وحدات ثم 3 بعدها بساعة وربع. تكرر هذا في 5 من آخر 14 ليلة، ويستحق أن تعرضه على طبيبك."))
        }
        if has("talk") {
            for i in 0..<18 {
                let at = Date().addingTimeInterval(-Double(40 - i * 2) * 600)
                try! db.save(Database.ChatLine(id: "q\(i)", date: at, fromUser: true, text: i % 3 == 0 ? "حلّل ما حدث بعد الغداء" : "طيب"))
                try! db.save(Database.ChatLine(id: "a\(i)", date: at.addingTimeInterval(30), fromUser: false, text: answer))
            }
        }
        let m = AppModel(defaults: defaults, database: db, live: false)
        if has("insights") { m.tab = .insights }
        if has("coach") || has("chat") || has("talk") { m.tab = .coach }
        if has("chat") { m.coach.pretendKey() }
        if has("logged") { m.log(units: 7) }
        if has("muted") { m.pretendMuted() }
        m.settings.meal.ratio = 10
        m.settings.meal.drop = 40
        if has("insights") || has("report") || has("habits") {
            m.pretendSteps(walks(h.doses))
            for (i, d) in h.doses.suffix(26).enumerated() where d.units >= 4 {
                let f = [("كبسة دجاج", 72, 18, 34), ("برجر وبطاطس", 80, 44, 32), ("فول وخبز", 55, 12, 20), ("بيض وتوست", 30, 22, 21)][i % 4]
                try? db.save(Meal(date: d.date, name: f.0, carbs: d.units * 9, guessed: f.1, fat: f.2, protein: f.3, dose: d.id))
            }
            m.importedForPictures()
        }
        if has("plates"), let d = h.doses.last {
            try? db.save(Meal(date: d.date.addingTimeInterval(300), name: "كبسة دجاج", carbs: 75, guessed: 70, fat: 32, protein: 30, dose: d.id))
            try? db.save(Meal(date: Date().addingTimeInterval(-25 * 60), name: "تفاحة", carbs: 20, guessed: 20))
            try? db.save(Meal.sugar(15, at: Date().addingTimeInterval(-140 * 60)))
            m.importedForPictures()
        }
        if has("report") { m.tab = .insights }
        if has("guess") || has("insights") {
            let at = Date().addingTimeInterval(-34 * 60), v = h.readings.value(at: at).map { Int($0) } ?? 120
            m.keep([.init(id: "1", date: at, start: v, path: [30: v + 6, 60: v + 14, 120: v - 8], phone: [30: v + 2, 60: v + 4], low: 6, why: "وجبتك دهنية، وجرعتها ما زالت تعمل، فالأقرب صعود بطيء ثم رجوع.")])
        }
        if has("insights") {
            m.keep((2...9).map { i in
                let at = Date().addingTimeInterval(-Double(i) * 7 * 3600), v = Int(h.readings.value(at: at) ?? 120)
                func near(_ m: Double, _ miss: Int) -> Int { Int(h.readings.value(at: at.addingTimeInterval(m * 60)) ?? 120) + (i % 2 == 0 ? miss : -miss) }
                return .init(id: "\(i)", date: at, start: v, path: [30: near(30, 7), 60: near(60, 13), 120: near(120, 21)], phone: [30: near(30, 8), 60: near(60, 17)])
            })
        }
        if has("meal") || has("camera") { m.coach.pretendKey() }
        m.pretendLearned()
        m.analyse()
        return m
    }

    /// As long as a real one: several paragraphs of Arabic with numbers among them.
    static let answer = "قراءاتك بعد الغداء بقيت بين 96 و158. الصعود بدأ بعد نصف ساعة، ووصل أعلاه عند 158 بعد ساعة وربع، ثم رجع ببطء.\n\nالجرعة 8 وحدات مضى عليها ساعة، وباقي من عملها ساعتان. المسجل 75 غ، وهي قريبة من 80 غ التي تغطيها الجرعة حسب معاملك.\n\nأتوقعك حول 120 بعد نصف ساعة و110 بعد ساعة، وهذا تقدير من 3 وجبات مشابهة فقط.\n\nراقب القراءة كل ربع ساعة، وإذا نزلت بسرعة فافتح التطبيق."

    static let meal = MealGuess(name: "برجر وبطاطس", items: [.init(name: "خبز البرجر", carbs: 30), .init(name: "بطاطس", carbs: 45)], carbs: 75, carbsLow: 60, carbsHigh: 95, fat: 42, protein: 32, sure: .medium, note: "الصوص غير محسوب بدقة.")

    static func walks(_ doses: [Dose]) -> StepLog {
        let cal = Calendar.current, busy = Set(doses.enumerated().filter { $0.offset % 2 == 0 }.map { cal.dateInterval(of: .hour, for: $0.element.date)!.start })
        let end = cal.dateInterval(of: .hour, for: Date())!.start
        return StepLog(hours: (0..<(40 * 24)).reversed().map { end.addingTimeInterval(-Double($0) * 3600) }.map { .init(start: $0, steps: busy.contains($0) ? 2600 : cal.component(.hour, from: $0) > 8 ? 210 : 5) })
    }

    static func history(now: Date, falling: Bool, days: Int = 45, swing: Double = 1) -> (readings: [GlucoseReading], doses: [Dose]) {
        var seed: UInt64 = 7
        func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
        func normal() -> Double { (random() + random() + random() + random() - 2) * 1.7 }
        let cal = Calendar.current, first = cal.startOfDay(for: now.addingTimeInterval(-Double(days) * 86400))
        var doses: [Dose] = [], meals: [(Date, Double, Double)] = []
        for d in 0...days {
            for (hour, units) in [(13.4, 9.0), (18.6, 5.0), (22.0, 9.0), (1.2, 3.0)] where random() < 0.86 {
                let at = first.addingTimeInterval((Double(d) * 24 + hour + normal() * 0.6) * 3600)
                guard at < now.addingTimeInterval(-95 * 60) else { continue }
                let u = max(1, Int((units + normal() * 1.6).rounded()))
                doses.append(Dose(date: at, units: u))
                meals.append((at.addingTimeInterval((6 + normal() * 9) * 60), Double(u) * ((hour < 4 ? 0.8 : 1.04) + normal() * 0.17 * swing), units))
            }
        }
        if !falling { let at = now.addingTimeInterval(-82 * 60); doses.append(Dose(date: at, units: 8)); meals.append((at.addingTimeInterval(420), 8.6, 9)) }
        else { let at = now.addingTimeInterval(-88 * 60); doses.append(Dose(date: at, units: 9)); meals.append((at, 5.1, 9)) }
        func bump(_ m: Double, _ peak: Double) -> Double { m <= 0 ? 0 : (1 - (1 + m / peak) * exp(-m / peak)) * min(1, max(0, (700 - m) / 350)) }
        var out: [GlucoseReading] = [], drift = 0.0, last: Double?
        var t = now.addingTimeInterval(-Double(days) * 86400 - 60)
        while t <= now {
            drift = drift * 0.985 + normal() * 1.5
            let hour = Double(cal.component(.hour, from: t)) + Double(cal.component(.minute, from: t)) / 60
            var g = 108 + drift + 8 * sin((hour - 4) / 24 * 2 * .pi)
            for (at, size, _) in meals { let m = t.timeIntervalSince(at) / 60; if m > 0, m < 700 { g += size * 15 * bump(m, 26) } }
            for d in doses { let m = t.timeIntervalSince(d.date) / 60; if m > 0, m < 700 { g -= Double(d.units) * 15.4 * bump(m, 44) } }
            let v = min(max(g, 44), 330)
            out.append(GlucoseReading(date: t, mgdl: Int(v.rounded()), rate: last.map { ((v - $0) / 5 * 10).rounded() / 10 }))
            last = v
            t = t.addingTimeInterval(300)
        }
        if falling {
            let tail = [149, 157, 163, 167, 168, 166, 163, 158, 153, 147, 140, 133, 126, 118, 110, 101, 93]
            for (k, v) in tail.enumerated() {
                let i = out.count - tail.count + k
                out[i] = GlucoseReading(date: out[i].date, mgdl: v, rate: Double(v - (k == 0 ? 141 : tail[k - 1])) / 5)
            }
        }
        return (out, doses)
    }
}
#endif
