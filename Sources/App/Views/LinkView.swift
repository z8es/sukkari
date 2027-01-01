import SwiftUI
import UIKit

/// Three steps to Claude on the person's own subscription: a copy on his server, the connector, and the task that wakes Claude.
struct LinkView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var link: CloudLink
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var token = ""
    @State private var copied: String?
    @State private var asksOff = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if model.settings.cloud { Button("أطفئ الربط واحذف النسخة", role: .destructive) { asksOff = true } } else { Button { link.turnOn() } label: { Text("شغّل الربط").font(Theme.sans(18, .bold)) } }
                    if link.isBusy { HStack { ProgressView(); Text("لحظة").foregroundStyle(Theme.soft) } }
                    if let p = link.problem { Text(p).foregroundStyle(Theme.low) }
                } header: { Text("1. نسخة على سيرفرك") } footer: { Text("تُحفظ نسخة من آخر 90 يوماً من قراءاتك وجرعاتك ووجباتك في حسابك في Neon، ليقرأها Claude. الإطفاء يحذفها كلها.") }
                if let p = link.pair {
                    Section {
                        copy("رابط الموصل", p.url)
                        LabeledContent("الرمز") { Text(p.code).font(.system(size: 24, weight: .bold, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled) }
                        Button("رمز جديد") { link.newCode() }
                    } header: { Text("2. الموصل في Claude") } footer: { Text("من claude.ai: الإعدادات، ثم Connectors، ثم أضف موصلاً مخصصاً بهذا الرابط. تفتح صفحة تطلب الرمز. الرمز يعمل 10 دقائق ومرة واحدة.") }
                }
                if model.settings.cloud || link.pair != nil {
                    Section {
                        if link.pair == nil { Button("أظهر رابط الموصل ورمزه") { link.newCode() } }
                        copy("نص المهمة", CloudLink.taskPrompt, shown: "انسخ")
                        if link.hasTask { Label("المهمة محفوظة. اكتب لي من تبويب Claude.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.dose); Button("احذفها", role: .destructive) { link.removeTask() } } else {
                            if CloudLink.knownTask == nil { TextField("رابط المهمة (Fire URL)", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled().environment(\.layoutDirection, .leftToRight) }
                            // The system's own paste button: one touch, and no question about the clipboard.
                            HStack {
                                SecureField("رمز المهمة (sk-ant-oat…)", text: $token).textContentType(.password).environment(\.layoutDirection, .leftToRight)
                                PasteButton(payloadType: String.self) { s in
                                    guard let t = s.first else { return }
                                    DispatchQueue.main.async { token = CloudLink.clean(t); if CloudLink.knownTask != nil { save() } }
                                }.labelStyle(.iconOnly).tint(Theme.dose)
                            }
                            Button { save() } label: { Text("احفظ المهمة").font(Theme.sans(18, .bold)) }
                            if let p = link.taskProblem { Text(p).foregroundStyle(Theme.low) }
                        }
                    } header: { Text("3. المهمة التي توقظ Claude") } footer: { Text("من موقع Claude افتح Code ثم Routines: مهمة جديدة بهذا النص، ومعها موصل سكري فقط، ومشغّلها API. الرابط والرمز يُحفظان في سلسلة مفاتيح الآيفون فقط، وكل رد يُحسب من استخدام اشتراكك.") }
                }
            }
            .textCase(nil)
            .sheetStyle("ربط Claude") { dismiss() }
        }
        .confirmationDialog("تحذف النسخة من السيرفر وتقطع الربط؟", isPresented: $asksOff, titleVisibility: .visible) { Button("احذف واقطع", role: .destructive) { link.turnOff() }; Button("لا", role: .cancel) {} }
    }

    private func save() { if link.setTask(url: url, token: token) { url = ""; token = ""; UINotificationFeedbackGenerator().notificationOccurred(.success) } else { UINotificationFeedbackGenerator().notificationOccurred(.error) } }

    private func copy(_ name: String, _ text: String, shown: String? = nil) -> some View {
        Button { UIPasteboard.general.string = text; copied = name; UINotificationFeedbackGenerator().notificationOccurred(.success) } label: {
            HStack { Text(name).foregroundStyle(Theme.ink); Spacer(); Text(copied == name ? "نُسخ" : shown ?? text).foregroundStyle(Theme.dose).lineLimit(1).truncationMode(.middle); Image(systemName: copied == name ? "checkmark" : "doc.on.doc").foregroundStyle(Theme.dose) }
        }
    }
}
