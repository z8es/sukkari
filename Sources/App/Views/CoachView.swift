import SwiftUI

struct CoachView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var coach: Coach
    @State private var key = ""
    @State private var shown = 30
    @State private var showsLink = false

    private static let starters = ["كيف كانت ليلتي؟", "ما سبب آخر ارتفاع؟", "حلّل أسبوعي", "هل معاملي مضبوط؟"]

    var body: some View {
        NavigationStack {
            Group { if coach.canAsk { talk } else { connect } }
                .background(Theme.paper.ignoresSafeArea())
                .toolbar {
                    ToolbarItem(placement: .principal) { Text("Claude").font(Theme.sans(18, .bold)).foregroundStyle(Theme.ink) }
                    if !coach.lines.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) { Button { coach.clear() } label: { Image(systemName: "square.and.pencil").foregroundStyle(Theme.ink) }.accessibilityLabel("محادثة جديدة") }
                    }
                }
                .toolbarBackground(Theme.paper, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showsLink) { LinkView(link: model.cloud) }
        #if DEBUG
        .task { if Demo.has("cloud") { model.cloud.pretend(); showsLink = true } }
        #endif
    }

    private var showsWay: Bool {
        #if DEBUG
        if Demo.has("demo") { return true }
        #endif
        return CloudLink.isAvailable
    }

    // MARK: First time

    private var connect: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Title("اربط Claude ببياناتك")
                Text("يقرأ قراءاتك وجرعاتك، ويجيب عن أسئلتك، ويكتب لك مراجعة قصيرة كل صباح.").font(Theme.sans(17)).foregroundStyle(Theme.soft)
                if showsWay {
                    Button { showsLink = true } label: { Text("على اشتراكي في Claude").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 56) }.buttonStyle(Solid(color: Theme.dose))
                    Text("أو بمفتاح API، والرد معه أسرع:").font(Theme.sans(16, .bold)).foregroundStyle(Theme.ink).padding(.top, 8)
                }
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "من claude.ai افتح Settings ثم Billing، وتحت API credits اختر Link organization. خطة Max تعطيك 100 دولار كل شهر.")
                    step(2, "من platform.claude.com افتح API keys وأنشئ مفتاحاً.")
                    step(3, "الصق المفتاح هنا. يُحفظ في سلسلة مفاتيح الآيفون فقط.")
                }
                SecureField("sk-ant-…", text: $key)
                    .textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                Button { coach.setKey(key); key = "" } label: { Text("اربط").font(Theme.sans(18, .bold)).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(Solid(color: Coach.looksLikeKey(key) ? Theme.dose : Theme.soft.opacity(0.5)))
                    .disabled(!Coach.looksLikeKey(key))
                Text("عند كل سؤال تُرسل قراءاتك وجرعاتك الأخيرة إلى Anthropic. التنبيهات تعمل بدون هذا كله.").font(Theme.sans(14, relativeTo: .footnote)).foregroundStyle(Theme.soft)
            }
            .padding(22)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(Theme.sans(17, .bold)).foregroundStyle(Theme.dose).frame(width: 18)
            Text(text).font(Theme.sans(16)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Conversation

    /// A plain stack of the latest messages. A lazy one guesses the heights it has not drawn, and scrolling to its end while the keyboard
    /// leaves and a row comes can send it round in circles until the app is closed.
    private var talk: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if coach.lines.isEmpty, coach.writing.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Title("اسأل عن بياناتك")
                                ForEach(Self.starters, id: \.self) { s in
                                    Button { coach.ask(s) } label: { Text(s).font(Theme.sans(17, .medium)).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).padding(.horizontal, 16) }.buttonStyle(Outline())
                                }
                            }
                            .padding(.top, 24)
                        }
                        if coach.lines.count > shown {
                            Button { shown += 30 } label: { Text("رسائل أقدم").font(Theme.sans(16, .medium)).frame(maxWidth: .infinity, minHeight: 46) }.buttonStyle(Outline())
                        }
                        ForEach(coach.lines.suffix(shown)) { Line(text: $0.text, fromUser: $0.fromUser, date: $0.date) }
                        if coach.isWaiting { HStack(spacing: 10) { ProgressView(); Text("وصلت Claude. الرد غالباً خلال نصف دقيقة، ويصلك إشعار به.").font(Theme.sans(16)).foregroundStyle(Theme.soft) } }
                        if coach.isBusy {
                            if coach.writing.isEmpty { HStack(spacing: 10) { ProgressView(); Text("يقرأ بياناتك").font(Theme.sans(16)).foregroundStyle(Theme.soft) } } else { Line(text: coach.writing, fromUser: false, date: nil) }
                        }
                        ForEach(coach.asks) { a in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(a.action.words).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
                                if let why = a.why { Text(why).font(Theme.sans(15)).foregroundStyle(Theme.soft) }
                                HStack(spacing: 10) {
                                    Button { coach.accept(a) } label: { Text("نفّذ").font(Theme.sans(17, .bold)).frame(maxWidth: .infinity, minHeight: 48) }.buttonStyle(Solid(color: Theme.dose))
                                    Button { coach.refuse(a) } label: { Text("لا").font(Theme.sans(17, .medium)).frame(width: 84, height: 48) }.buttonStyle(Outline())
                                }
                            }
                            .card()
                        }
                        if let p = coach.problem {
                            Label(p, systemImage: "exclamationmark.triangle").font(Theme.sans(15, relativeTo: .subheadline)).foregroundStyle(Theme.low)
                            if coach.canRetry { Button { coach.send() } label: { Text("أعد الإرسال").font(Theme.sans(17, .bold)).frame(maxWidth: .infinity, minHeight: 48) }.buttonStyle(Solid(color: Theme.dose)) }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(coach.lines.isEmpty ? .top : .bottom)
                .onChange(of: coach.lines.count) { scroll.scrollTo("end", anchor: .bottom) }
                .onChange(of: coach.asks.count) { scroll.scrollTo("end", anchor: .bottom) }
                .onChange(of: coach.writing.count / 60) { scroll.scrollTo("end", anchor: .bottom) }
            }
            Writer(coach: coach)
        }
    }
}

/// The box he writes in. On its own, so that a letter typed draws this line again and not the whole conversation.
private struct Writer: View {
    @ObservedObject var coach: Coach
    @State private var question = ""
    @FocusState private var typing: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("اكتب سؤالك", text: $question, axis: .vertical).lineLimit(1...5).focused($typing).font(Theme.sans(17)).accessibilityIdentifier("ask")
                .padding(.horizontal, 14).padding(.vertical, 11).background(Theme.card, in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
            Button {
                if coach.isBusy { coach.stop(); return }
                let q = question
                typing = false
                question = ""
                coach.ask(q)
            } label: { Image(systemName: coach.isBusy ? "stop.fill" : "arrow.up").font(.system(size: 18, weight: .bold)).frame(width: 46, height: 46) }
                .buttonStyle(Solid(color: Theme.dose))
                .disabled(!coach.isBusy && question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(coach.isBusy ? "إيقاف" : "إرسال")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

/// One message. A long press copies it.
private struct Line: View {
    let text: String, fromUser: Bool, date: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(Theme.sans(17, fromUser ? .medium : .regular))
                .foregroundStyle(Theme.ink)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(fromUser ? 14 : 0)
                .background(fromUser ? Theme.dose.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contextMenu { Button { UIPasteboard.general.string = text } label: { Label("انسخ", systemImage: "doc.on.doc") } }
            if let date, !fromUser { Text(Say.line(Say.day(date) + "،", Say.clock(date))).font(Theme.sans(12, relativeTo: .caption2)).foregroundStyle(Theme.soft) }
        }
    }
}
