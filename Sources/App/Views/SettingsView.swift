import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var picksFile = false
    @State private var importing = false
    @State private var message: String?
    @State private var export: URL?
    @State private var key = ""
    @State private var showsLink = false
    @State private var notificationsOn = true
    @State private var alarmOn = true

    var body: some View {
        NavigationStack {
            Form {
                alerts
                dose
                MealFields()
                history
                claude
                Section {
                    Toggle("القراءة على شاشة القفل", isOn: $model.settings.lockScreenCard)
                    Button("ابحث عن حساس جديد") { model.findNewSensor(); dismiss() }
                } header: { Text("الشاشة والحساس") } footer: {
                    Text("بطاقة شاشة القفل تتجدد كلما فتحت التطبيق أو سجلت جرعة، وتبقى حتى 8 ساعات. لا تغلق التطبيق بالسحب إلى الأعلى، لأن ذلك يوقف القراءة في الخلفية.")
                }
                Section {
                    Text("سكري تطبيق شخصي وليس جهازاً طبياً. تنبيهات تطبيق Dexcom تبقى مفعّلة دائماً، وعند الشك افحص بالإصبع.")
                        .font(Theme.sans(14, relativeTo: .footnote)).foregroundStyle(Theme.soft)
                }
            }
            .sheetStyle("الإعدادات") { dismiss() }
        }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.commaSeparatedText, .plainText]) { readFile($0) }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("حسناً") {} }
        .task { await check() }
        .sheet(isPresented: $showsLink) { LinkView(link: model.cloud) }
    }

    private func check() async {
        notificationsOn = await model.notifier.isAllowed()
        alarmOn = LoudAlarm.isAllowed()
    }

    private var alerts: some View {
        Section {
            if !notificationsOn {
                Button { Task { if !(await model.notifier.allow()) { openSettings() }; await check() } } label: { Label("التنبيهات متوقفة. شغّلها", systemImage: "bell.slash.fill").foregroundStyle(Theme.low) }
            }
            Toggle("قبل الهبوط", isOn: $model.settings.rules.warnsBeforeLow)
            Picker("مبكّر إلى أي حد", selection: $model.settings.caution) { ForEach(Trainer.Caution.allCases) { Text($0.label).tag($0) } }
            if let tested = model.personal?.choices?[model.settings.caution.rawValue], tested.lows > 0 {
                Text("جرّبته على آخر \(Say.days(max(1, Int(tested.testDays.rounded())))) من قراءاتك: سبق \(tested.warned) من \(Say.lows(tested.lows)) بنحو \(Say.duration(minutes: tested.medianLead))، مع \(Say.decimal(tested.extraPerDay)) تنبيه زائد في اليوم.")
                    .font(Theme.sans(14, relativeTo: .footnote)).foregroundStyle(Theme.soft)
            }
            Toggle("عند النزول السريع", isOn: $model.settings.rules.warnsOnFall)
            Toggle("عند الارتفاع", isOn: $model.settings.rules.warnsOnRise)
            Toggle("إذا بقي مرتفعاً ساعة", isOn: $model.settings.rules.warnsOnHigh)
            if model.settings.rules.warnsOnHigh {
                Picker("المرتفع يبدأ من", selection: $model.settings.rules.high) { ForEach([160, 180, 200, 220, 250], id: \.self) { Text("\($0)").tag($0) } }
            }
            Toggle("فحص قبل النوم", isOn: $model.settings.rules.nightCheck)
            if model.settings.rules.nightCheck { BedtimePicker(bedtime: $model.settings.rules.bedtime) }
            if LoudAlarm.isAvailable {
                Picker("منبه للهبوط يتجاوز الصامت", selection: $model.settings.loud) { ForEach(LoudAlarm.Mode.allCases) { Text($0.label).tag($0) } }
                if model.settings.loud != .off, !alarmOn {
                    Button { Task { if !(await LoudAlarm.allow()) { openSettings() }; await check() } } label: { Label("اسمح بالمنبه", systemImage: "alarm").foregroundStyle(Theme.low) }
                }
            }
        } header: { Text("التنبيهات") } footer: {
            Text("«حذر» ينبه أبكر مع تنبيهات زائدة أكثر، و«هادئ» العكس. فحص النوم يكلمك فقط إذا كان احتمال الهبوط قبل 8 ص عالياً. تنبيه الهبوط الفعلي تحت 70 يعمل دائماً.")
        }
    }

    private var dose: some View {
        Section {
            Picker("مدة عمل الجرعة", selection: $model.settings.rules.doseMinutes) { ForEach([120, 150, 180, 210, 240, 270, 300], id: \.self) { Text(Say.duration(minutes: $0)).tag($0) } }
            Picker("نبهني قبل النهاية بـ", selection: $model.settings.rules.doseLeadMinutes) { ForEach([5, 10, 15, 20, 30], id: \.self) { Text(Say.duration(minutes: $0)).tag($0) } }
        } header: { Text("الجرعة") } footer: {
            Text("مفعول الإنسولين السريع يمتد عادة من 3 إلى 5 ساعات حسب نشرته.")
        }
    }

    private var history: some View {
        Section {
            if model.settings.health { Toggle("الربط مع تطبيق صحة", isOn: $model.settings.health) } else { Button { model.connectHealth() } label: { Label("اربط تطبيق صحة: الخطوات والجرعات", systemImage: "figure.walk") } }
            Button { importHealth() } label: { Label("استورد من تطبيق صحة", systemImage: "heart") }
            Button { picksFile = true } label: { Label("استورد ملف Clarity", systemImage: "doc") }
            if let export { ShareLink(item: export) { Label("شارك الملف", systemImage: "square.and.arrow.up") } } else {
                Button { do { export = try model.exportFile() } catch { message = error.localizedDescription } } label: { Label("جهّز نسخة من بياناتي", systemImage: "tray.and.arrow.down") }
            }
            if importing || model.isLearning { HStack { ProgressView(); Text(importing ? "يستورد" : "يتعلم من بياناتك").foregroundStyle(Theme.soft) } }
        } header: { Text("بياناتي") } footer: {
            Text("ملف Clarity أفضل لأنه يجلب جرعاتك السابقة أيضاً: من موقع Clarity اختر Export ثم 90 يوماً. كل شيء يبقى على جوالك.")
        }
    }

    private var claude: some View {
        Section {
            if CloudLink.isAvailable {
                Button { showsLink = true } label: { LabeledContent("على اشتراكي", value: model.cloud.canWake ? "مربوط" : model.settings.cloud ? "ناقص خطوة" : "غير مربوط") }.foregroundStyle(Theme.ink)
                if model.cloud.canWake { Toggle("يتابع سكري من نفسه", isOn: $model.settings.follows) }
            }
            if model.coach.hasKey {
                LabeledContent("المفتاح", value: "محفوظ")
                LabeledContent("تكلفة هذا الشهر", value: String(format: "%.2f دولار", model.coach.spentThisMonth))
                Toggle("مراجعة يومية", isOn: $model.settings.dailyReview)
                Button("احذف المفتاح", role: .destructive) { model.coach.setKey(nil); model.objectWillChange.send() }
            } else {
                SecureField("مفتاح API", text: $key).textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never).environment(\.layoutDirection, .leftToRight)
                Button("احفظ المفتاح") { model.coach.setKey(key); key = ""; model.objectWillChange.send() }.disabled(!Coach.looksLikeKey(key))
            }
        } header: { Text("Claude") } footer: {
            Text("المفتاح يُحفظ في سلسلة مفاتيح الآيفون فقط. عند سؤال Claude أو تصوير وجبة أو عمل المراجعة اليومية تُرسل الصورة وقراءاتك وجرعاتك ووجباتك وخطواتك الأخيرة إلى Anthropic. التنبيهات لا تحتاج إلى Claude ولا إلى الإنترنت.")
        }
    }

    private func importHealth() {
        importing = true
        Task { @MainActor in
            defer { importing = false }
            do {
                let r = try await HealthHistory.load()
                let added = try model.importHistory(r)
                message = added.readings == 0 ? "كل قراءات تطبيق صحة موجودة لديك." : "أُضيف \(added.readings) قراءة. بدأ التعلم منها."
            } catch { message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        }
    }

    private func readFile(_ result: Result<URL, Error>) {
        importing = true
        Task { @MainActor in
            defer { importing = false }
            do { message = await model.importFile(try result.get()) } catch { message = error.localizedDescription }
        }
    }

    private func openSettings() { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
}

/// Nine in the evening to four in the morning: the hours the night check was tested on.
struct BedtimePicker: View {
    @Binding var bedtime: Int
    static let choices = Array(stride(from: 21 * 60, to: 24 * 60, by: 30)) + Array(stride(from: 0, through: 4 * 60, by: 30))
    var body: some View {
        Picker("وقت النوم", selection: $bedtime) { ForEach(Self.choices, id: \.self) { Text(Say.clock(minute: $0)).tag($0) } }
    }
}
