import SwiftUI

/// The first opening: three things worth allowing, each with its reason.
struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var notifications = false
    @State private var alarm = false
    @State private var history: String?
    @State private var busy = false
    @State private var picksFile = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("سكري").font(Theme.number(54)).foregroundStyle(Theme.ink)
                    Text("يقرأ حساسك مباشرة، ويتوقع الساعة القادمة، ويتعلم من جسمك.").font(Theme.sans(19)).foregroundStyle(Theme.soft)
                }
                item("bell.badge", "التنبيهات", "لتصلك قبل الهبوط، لا بعده.", done: notifications, "اسمح") {
                    Task { notifications = await model.notifier.allow() }
                }
                if LoudAlarm.isAvailable {
                    item("alarm", "منبه الليل", "يوقظك عند الهبوط حتى لو كان الجوال صامتاً.", done: alarm, "اسمح") { Task { alarm = await LoudAlarm.allow() } }
                }
                item("clock.arrow.circlepath", "تاريخك السابق", history ?? "ليتعلم منك من اليوم الأول بدل أن يبدأ من الصفر.", done: history != nil, busy ? "يستورد" : "من تطبيق صحة") { importHealth() }
                if history == nil {
                    Button { picksFile = true } label: { Text("أو اختر ملف Clarity، ويجلب جرعاتك أيضاً").font(Theme.sans(16, .bold)).foregroundStyle(Theme.dose).frame(minHeight: 44) }
                }
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "moon.zzz").font(.system(size: 24)).foregroundStyle(Theme.dose).frame(width: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("متى تنام عادة؟").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink)
                        Text("أفحص ليلتك في هذا الوقت، وأكلمك فقط إذا كان الهبوط محتملاً.").font(Theme.sans(16)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                        BedtimePicker(bedtime: $model.settings.rules.bedtime).labelsHidden().pickerStyle(.menu).tint(Theme.dose).padding(.leading, -12)
                    }
                }
                Button { model.settings.finishedSetup = true; model.appeared() } label: { Text("ابدأ").font(Theme.sans(20, .bold)).frame(maxWidth: .infinity, minHeight: 58) }.buttonStyle(Solid(color: Theme.dose))
                Text("أبقِ تطبيق Dexcom وتنبيهاته مفعّلة دائماً. سكري يساعدك إلى جانبه ولا يحل محله.").font(Theme.sans(15, relativeTo: .footnote)).foregroundStyle(Theme.soft)
            }
            .padding(26)
        }
        .background(Theme.paper.ignoresSafeArea())
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            Task { @MainActor in
                do {
                    let url = try result.get(), open = url.startAccessingSecurityScopedResource()
                    defer { if open { url.stopAccessingSecurityScopedResource() } }
                    let c = try ClarityFile.parse(String(contentsOf: url, encoding: .utf8))
                    let added = try model.importHistory(c.readings, doses: c.doses)
                    history = "أُضيف \(added.readings) قراءة و\(Say.doses(added.doses))."
                } catch { history = nil }
            }
        }
        .task { notifications = await model.notifier.isAllowed(); alarm = LoudAlarm.isAllowed() }
    }

    private func importHealth() {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let added = try model.importHistory(await HealthHistory.load())
                history = "أُضيف \(added.readings) قراءة."
            } catch { history = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        }
    }

    private func item(_ icon: String, _ title: String, _ why: String, done: Bool, _ action: String, _ run: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: done ? "checkmark.circle.fill" : icon).font(.system(size: 24)).foregroundStyle(done ? Theme.land : Theme.dose).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink)
                Text(why).font(Theme.sans(16)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if !done { Button(action, action: run).font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose).frame(minHeight: 40).disabled(busy) }
            }
        }
    }
}
