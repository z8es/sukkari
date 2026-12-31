import ImageIO
import PhotosUI
import SwiftUI

/// The meal, in the place of the wheel: a small camera, then the carbohydrate and the units, then one press.
struct MealCard: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var lens = Lens()
    @State private var picked: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var guess: MealGuess?
    @State private var problem: String?
    @State private var carbs = 0
    /// Set once the units are moved by hand; until then they follow the carbohydrate.
    @State private var byHand: Int?
    /// A blurry guess gives no units until its carbohydrate has been looked at.
    @State private var checked = false
    @State private var job: Task<Void, Never>?
    @State private var asksNumbers = false
    @State private var words = ""
    @State private var isAsking = false
    /// When it was eaten; nil is now.
    @State private var eaten: Date?
    @State private var hasWheel = false
    /// What this meal did the last time.
    @State private var before: String?
    @FocusState private var types: Bool
    let now: Date
    var close: () -> Void

    var body: some View {
        Group { if let guess { result(guess) } else { VStack(spacing: 0) { camera; habits; writing } } }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .onAppear {
                #if DEBUG
                if Demo.has("meal") { show(Demo.meal); return }
                #endif
                lens.start()
            }
            .onDisappear { job?.cancel(); lens.stop() }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task { @MainActor in if let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d) { eaten = Self.taken(d); read(i) } else { problem = "ما قدرت أفتح الصورة." } }
            }
            .sheet(isPresented: $asksNumbers) { MealNumbers() }
    }

    // MARK: Eaten before

    @ViewBuilder private var habits: some View {
        if !model.habits.isEmpty, !isAsking {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(model.habits) { h in
                        Button { again(h) } label: {
                            HStack(spacing: 7) {
                                Text(h.last.name).font(Theme.sans(16, .bold)).foregroundStyle(Theme.ink)
                                Text("\(h.last.carbs) غ").font(Theme.sans(14)).foregroundStyle(Theme.soft)
                            }
                            .lineLimit(1).padding(.horizontal, 14).frame(height: 44).background(Theme.dose.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.plain).accessibilityLabel("كرّر \(h.last.name)، \(h.last.carbs) غ كارب")
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 12)
        }
    }

    /// The same plate again: no picture, no waiting.
    private func again(_ h: MealHabit) {
        types = false
        problem = nil
        lens.stop()
        before = h.words
        show(h.guess)
    }

    // MARK: Words

    private var writing: some View {
        HStack(spacing: 8) {
            TextField("أو اكتب وش أكلت ومتى", text: $words).font(Theme.sans(17)).focused($types).submitLabel(.send).onSubmit { describe() }
                .padding(.horizontal, 14).frame(height: 48).background(Theme.paper, in: Capsule())
            Button { describe() } label: { Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).frame(width: 48, height: 48) }
                .buttonStyle(Solid(color: Theme.dose)).disabled(told.isEmpty || isAsking).opacity(told.isEmpty ? 0.4 : 1).accessibilityLabel("أرسل الوصف")
        }
        .padding(12)
    }

    private var told: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func describe() {
        guard !told.isEmpty, !isAsking else { return }
        types = false
        problem = nil
        lens.stop()
        // Without Claude the words still make a meal; its carbohydrate is then set by hand.
        guard model.coach.canAsk else { byHandOnly(); return }
        ask(nil)
    }

    private func byHandOnly() {
        problem = nil
        show(MealGuess(name: told.isEmpty ? "وجبة" : String(told.prefix(40)), carbs: 0, carbsLow: 0, carbsHigh: 0, fat: 0, protein: 0, sure: .low))
    }

    /// When a picture from the library was taken, if that was today or last night.
    private static func taken(_ d: Data) -> Date? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let all = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any], let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: text).flatMap { (0...86400).contains(Date().timeIntervalSince($0)) ? $0 : nil }
    }

    // MARK: Camera

    private var camera: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else if lens.state == .ready { LensView(session: lens.session) } else { Theme.line.opacity(0.5) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: model.habits.isEmpty ? 290 : 250)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { shoot() }
        .overlay { cameraWords }
        .overlay(alignment: .bottom) {
            if image == nil, !isAsking, problem == nil, model.coach.canAsk {
                ZStack {
                    if lens.state == .ready {
                        Button { shoot() } label: { Circle().fill(.white).frame(width: 58, height: 58).overlay(Circle().stroke(.white, lineWidth: 3).padding(-6)).shadow(color: .black.opacity(0.25), radius: 6) }
                            .buttonStyle(.plain).accessibilityLabel("صوّر الوجبة")
                    }
                    HStack {
                        Spacer()
                        PhotosPicker(selection: $picked, matching: .images) { knob("photo") }.accessibilityLabel("اختر صورة")
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 18)
            }
        }
        .overlay(alignment: .topTrailing) { Button(action: close) { knob("xmark") }.padding(12).accessibilityLabel("إغلاق") }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func knob(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 44, height: 44).background(Theme.card.opacity(0.92), in: Circle())
    }

    @ViewBuilder private var cameraWords: some View {
        if let problem {
            VStack(spacing: 12) {
                Text(problem).font(Theme.sans(16, .medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                HStack(spacing: 22) {
                    Button("صوّر مرة ثانية") { self.problem = nil; image = nil; eaten = nil; lens.start() }.foregroundStyle(Theme.dose)
                    Button("سجّلها بيدي") { byHandOnly() }.foregroundStyle(Theme.ink)
                }
                .font(Theme.sans(17, .bold)).frame(minHeight: 44)
            }
            .padding(18).background(Theme.card, in: RoundedRectangle(cornerRadius: 20)).padding(28)
        } else if isAsking {
            HStack(spacing: 10) { ProgressView(); Text(model.coach.hasKey ? "أحسب الكارب" : "أحسب الكارب، نحو نصف دقيقة").font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink) }
                .padding(.horizontal, 20).frame(height: 50).background(Theme.card.opacity(0.94), in: Capsule())
        } else if !model.coach.canAsk {
            VStack(spacing: 10) {
                Text("التصوير يحتاج ربط Claude مرة واحدة.").font(Theme.sans(16, .medium)).foregroundStyle(Theme.ink)
                Button("اربطه الآن") { close(); model.tab = .coach }.font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose).frame(minHeight: 44)
            }
        } else if lens.state == .denied {
            Button("اسمح بالكاميرا من الإعدادات") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose)
        } else if lens.state == .missing {
            Text("لا توجد كاميرا. اختر صورة.").font(Theme.sans(16)).foregroundStyle(Theme.soft)
        }
    }

    private func shoot() {
        guard image == nil, !isAsking, model.coach.canAsk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        lens.shoot { if let i = $0 { read(i) } else { problem = "ما طلعت الصورة." } }
    }

    private func read(_ i: UIImage) {
        image = i
        lens.stop()
        ask(i)
    }

    private func ask(_ i: UIImage?) {
        isAsking = true
        job = Task { @MainActor in
            defer { isAsking = false }
            do {
                let jpeg = i?.forTravel()
                if i != nil, jpeg == nil { throw ClaudeClient.Failure.other("") }
                let g = try await model.coach.look(jpeg, words: told)
                guard !Task.isCancelled else { return }
                if g.isFood { show(g) } else { problem = i == nil ? "ما عرفت الأكل من الوصف." : "ما شفت أكل في الصورة." }
            } catch is CancellationError {} catch { problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        }
    }

    private func show(_ g: MealGuess) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        carbs = g.carbs
        checked = g.sure != .low
        if g.minutesAgo > 0 { eaten = Date().addingTimeInterval(-Double(g.minutesAgo) * 60) }
        withAnimation(.snappy) { guess = g }
    }

    // MARK: Result

    private func result(_ g: MealGuess) -> some View {
        let fatty = Meal.isFatty(fat: g.fat, protein: g.protein)
        let linked = model.dose(near: eaten ?? now)
        let base = model.plan(carbs: carbs, fatty: fatty, eaten: eaten, now: now), plan = byHand.map { base.split($0, fatty: fatty, rules: model.settings.meal) } ?? base
        let blocked = base.hold == .low || base.hold == .lowAhead || base.hold == .late || !checked
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let image { Image(uiImage: image).resizable().scaledToFill().frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.name).font(Theme.sans(19, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                    Text(fatty ? "دهنية، قد ترفعك بعد 3 ساعات" : g.carbsHigh > 0 ? "ليست دهنية" : "بدون تقدير").font(Theme.sans(14, relativeTo: .subheadline)).foregroundStyle(fatty ? Theme.high : Theme.soft)
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.soft).frame(width: 44, height: 44) }.accessibilityLabel("إغلاق")
            }
            if let before { said(before, Theme.ink) }
            stepper("\(carbs) غ كارب", g.carbsHigh > 0 && g.carbsLow == g.carbsHigh ? "كما سجلتها آخر مرة" : g.carbsHigh > 0 ? "المتوقع بين \(g.carbsLow) و\(g.carbsHigh)" : "حطه بنفسك", less: "كارب أقل", more: "كارب أكثر") { up in
                carbs = min(300, max(0, carbs + (up ? 5 : -5)))
                checked = true
                byHand = nil
            }
            when
            if !checked {
                said(g.carbsHigh > 0 ? "الكمية غير واضحة. عدّل الكارب أو أكّده." : "عدّل الكارب ثم أكّده.", Theme.high)
                Button { checked = true } label: { Text("\(carbs) غ صحيح").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 54) }.buttonStyle(Outline())
            } else {
                if let linked {
                    // The dose is already on the chart: the meal joins it, and no second one is offered.
                    said("معها جرعة \(Say.units(linked.units)) المسجلة \(Say.clock(linked.date)).", Theme.dose)
                } else {
                switch base.hold {
                case .late: said("مر عليها أكثر من ساعة ونصف، فلا وحدات. تنحفظ فقط.", Theme.soft)
                case .low: said("سكرك تحت 70. ارفعه أولاً، ثم احسب الجرعة.", Theme.low)
                case .lowAhead: said("متوقع هبوط قريب، فلا وحدات الآن.", Theme.low)
                case .noRatio where byHand == nil:
                    Button { asksNumbers = true } label: { Text("أدخل معاملك ليحسب الوحدات").font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose).frame(maxWidth: .infinity, minHeight: 48) }.buttonStyle(.plain)
                case .tooMany(let n) where byHand == nil: said("الحسبة \(Say.units(n))، أعلى من حدك \(model.settings.meal.mostUnits). راجع الكارب.", Theme.low)
                default:
                    stepper(plan.later > 0 ? "\(Say.units(plan.units, subject: true)) الآن" : Say.units(plan.units, subject: true),
                            plan.later > 0 ? "ثم \(Say.units(plan.later)) بعد \(Say.duration(minutes: plan.laterAfter))" : parts(base), less: "وحدة أقل", more: "وحدة أكثر") { up in
                        byHand = min(model.settings.meal.mostUnits, max(0, plan.units + plan.later + (up ? 1 : -1)))
                    }
                    if plan.later > 0 { said(parts(base), Theme.soft) }
                }
                }
                let units = linked != nil || blocked || (base.hold != nil && byHand == nil) ? 0 : plan.units
                Button { save(g, plan, units) } label: {
                    Text(units > 0 ? "سجّل \(Say.units(units))" : linked != nil ? "احفظ الوجبة" : "احفظ الوجبة بلا جرعة").font(Theme.sans(19, .bold, relativeTo: .title3)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(Solid(color: units > 0 ? Theme.dose : linked != nil ? Theme.dose : Theme.soft))
            }
            if !g.note.isEmpty { said(g.note, Theme.soft) }
        }
        .padding(18)
    }

    /// When it was eaten: five minutes at a time, or the wheel under the clock.
    private var when: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                time("chevron.right", "بعدها بخمس دقائق", 5)
                Button { types = false; withAnimation(.snappy) { hasWheel.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text("وقت الأكل").font(Theme.sans(15)).foregroundStyle(Theme.soft)
                        Text(eaten.map { Say.clock($0) } ?? "الآن").font(Theme.sans(19, .bold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("وقت الأكل، \(eaten.map { Say.clock($0) } ?? "الآن")")
                time("chevron.left", "قبلها بخمس دقائق", -5)
            }
            if hasWheel {
                DatePicker("وقت الأكل", selection: Binding(get: { eaten ?? Date() }, set: { eaten = $0; byHand = nil }), in: Date().addingTimeInterval(-86400)...Date()).datePickerStyle(.wheel).labelsHidden().frame(height: 120).clipped()
            }
        }
    }

    private func time(_ symbol: String, _ label: String, _ minutes: Double) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            let t = (eaten ?? Date()).addingTimeInterval(minutes * 60)
            withAnimation(.snappy(duration: 0.2)) { eaten = t > Date().addingTimeInterval(-60) ? nil : t; byHand = nil }
        } label: { Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.dose).frame(width: 48, height: 44).background(Theme.dose.opacity(0.1), in: Capsule()) }
            .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }

    /// The arithmetic in one line.
    private func parts(_ p: MealPlan) -> String {
        guard p.hold == nil else { return "بيدك" }
        var s = "الأكل \(Say.decimal(p.food))"
        if abs(p.correction) >= 0.1 { s += p.correction > 0 ? "، تصحيح \(Say.decimal(p.correction))" : "، ينقص \(Say.decimal(-p.correction))" }
        if p.working >= 0.1 { s += "، يعمل الآن \(Say.decimal(p.working))" }
        return s
    }

    private func said(_ text: String, _ color: Color) -> some View {
        Text(text).font(Theme.sans(14, relativeTo: .subheadline)).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }

    private func stepper(_ big: String, _ small: String, less: String, more: String, move: @escaping (Bool) -> Void) -> some View {
        func knob(_ symbol: String, _ label: String, _ up: Bool) -> some View {
            Button { UISelectionFeedbackGenerator().selectionChanged(); move(up) } label: {
                Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.dose).frame(width: 48, height: 48).background(Theme.dose.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
        }
        return HStack(spacing: 6) {
            knob("minus", less, false)
            VStack(spacing: 1) {
                Text(big).font(Theme.sans(21, .bold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                Text(small).font(Theme.sans(13, relativeTo: .caption)).foregroundStyle(Theme.soft)
            }
            .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
            knob("plus", more, true)
        }
    }

    private func save(_ g: MealGuess, _ p: MealPlan, _ units: Int) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let id = model.log(g, carbs: carbs, units: units, later: units > 0 ? p.later : 0, laterAfter: p.laterAfter, eaten: eaten)
        if let image { MealPhotos.save(image, for: id) }
        close()
    }
}

/// The person's own numbers, on one page.
struct MealNumbers: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { Form { MealFields() }.sheetStyle("معاملاتي") { dismiss() } } }
}

struct MealFields: View {
    @EnvironmentObject private var model: AppModel
    @State private var splits = false
    private static let ratios = stride(from: 2.0, through: 40, by: 0.5).map { $0 }

    var body: some View {
        Section {
            ratio("وحدة لكل", $model.settings.meal.ratio, none: "غير محدد")
            Toggle("معامل لكل وقت", isOn: Binding(get: { splits || model.settings.meal.byTime.contains { $0 > 0 } }, set: { splits = $0; if !$0 { model.settings.meal.byTime = [0, 0, 0, 0] } }))
            if splits || model.settings.meal.byTime.contains(where: { $0 > 0 }) {
                ForEach(MealTime.allCases) { t in ratio(t.label, $model.settings.meal.byTime[t.rawValue], none: "مثل الأساسي") }
            }
            Picker("الوحدة تنزّل السكر", selection: $model.settings.meal.drop) { Text("غير محدد").tag(0.0); ForEach(Array(stride(from: 10.0, through: 150, by: 5)), id: \.self) { Text(Say.decimal($0)).tag($0) } }
            Picker("الهدف", selection: $model.settings.meal.target) { ForEach(Array(stride(from: 90, through: 160, by: 5)), id: \.self) { Text("\($0)").tag($0) } }
            Picker("أعلى جرعة وجبة", selection: $model.settings.meal.mostUnits) { ForEach(4...40, id: \.self) { Text(Say.units($0)).tag($0) } }
        } header: { Text("معاملاتي") } footer: { Text("الوحدات تُحسب على الجوال من هذه الأرقام ومن الجرعة التي ما زالت تعمل. الصورة تعطي الكارب فقط.") }
        Section {
            Picker("الجزء الأول", selection: $model.settings.meal.nowShare) { Text("كلها مرة واحدة").tag(100); ForEach([80, 70, 60, 50, 40], id: \.self) { Text("\($0)%").tag($0) } }
            if model.settings.meal.nowShare < 100 { Picker("الباقي بعد", selection: $model.settings.meal.laterAfter) { ForEach([45, 60, 75, 90, 120, 150, 180], id: \.self) { Text(Say.duration(minutes: $0)).tag($0) } } }
        } header: { Text("الوجبة الدهنية") } footer: { Text("الدهنية هنا 30 غ دهون فأكثر، أو 20 غ مع 40 غ بروتين. مجموع الوحدات لا يزيد بالتقسيم.") }
    }

    private func ratio(_ name: String, _ value: Binding<Double>, none: String) -> some View {
        Picker(name, selection: value) { Text(none).tag(0.0); ForEach(Self.ratios, id: \.self) { Text("\(Say.decimal($0)) غ").tag($0) } }
    }
}
