import Foundation

/// Talks to the Claude API directly from the phone, with the person's own key.
struct ClaudeClient {
    static let model = "claude-opus-5-6"
    /// US dollars per million tokens, from the Claude pricing page, December 2026.
    static let inputPrice = 4.0, outputPrice = 20.0

    struct Message: Codable, Equatable {
        enum Role: String, Codable { case user, assistant }
        var role: Role
        var content: String
    }

    enum Event: Equatable {
        case text(String)
        case cost(Double)
    }

    enum Failure: LocalizedError, Equatable {
        case badKey, noCredit, busy, offline, declined, tooLong, other(String)

        var errorDescription: String? {
            switch self {
            case .badKey: return "المفتاح غير صحيح أو أُلغي. راجعه في الإعدادات."
            case .noCredit: return "انتهى رصيد الـ API لهذا الشهر، أو لم يُربط بعد من إعدادات Claude."
            case .busy: return "الخدمة مشغولة الآن. جرّب بعد دقيقة."
            case .offline: return "لا يوجد اتصال بالإنترنت."
            case .declined: return "لم أستطع الإجابة عن هذا السؤال."
            case .tooLong: return "انقطعت الإجابة لطولها. اسأل سؤالاً أضيق."
            case .other(let m): return "تعذر الوصول إلى Claude. \(m)"
            }
        }
    }

    private struct Body: Encodable {
        var model = ClaudeClient.model
        var max_tokens = 16000
        var stream = true
        var system: String
        var messages: [Message]
    }

    var key: String
    var session: URLSession = .shared

    func send(system: String, messages: [Message], timeout: TimeInterval = 120) -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { out in
            let task = Task {
                do {
                    var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: timeout)
                    request.httpMethod = "POST"
                    request.setValue(key, forHTTPHeaderField: "x-api-key")
                    request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                    request.setValue("application/json", forHTTPHeaderField: "content-type")
                    request.httpBody = try JSONEncoder().encode(Body(system: system, messages: messages))
                    let (bytes, response) = try await session.bytes(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard code == 200 else {
                        var text = ""
                        for try await line in bytes.lines { text += line; if text.count > 4000 { break } }
                        throw Self.failure(code, text)
                    }
                    var parser = StreamParser()
                    for try await line in bytes.lines {
                        for event in try parser.read(line) { out.yield(event) }
                    }
                    out.finish()
                } catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(e.code) {
                    out.finish(throwing: Failure.offline)
                } catch {
                    out.finish(throwing: error)
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    static func failure(_ code: Int, _ body: String) -> Failure {
        let error = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["error"] as? [String: Any]
        let message = error?["message"] as? String ?? ""
        switch code {
        case 401, 403: return .badKey
        case 402: return .noCredit
        case 400 where message.lowercased().contains("credit"): return .noCredit
        case 429, 500, 503, 529: return .busy
        default: return .other("(\(code)) \(message.prefix(140))")
        }
    }

    /// Reads the server's event stream one line at a time.
    struct StreamParser {
        private var input = 0, output = 0

        mutating func read(_ line: String) throws -> [Event] {
            guard line.hasPrefix("data:"), let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any],
                  let type = json["type"] as? String else { return [] }
            func count(_ usage: Any?) {
                guard let u = usage as? [String: Any] else { return }
                if let i = u["input_tokens"] as? Int { input = max(input, i) }
                if let o = u["output_tokens"] as? Int { output = max(output, o) }
            }
            switch type {
            case "message_start":
                count((json["message"] as? [String: Any])?["usage"])
            case "content_block_delta":
                if let d = json["delta"] as? [String: Any], d["type"] as? String == "text_delta", let t = d["text"] as? String { return [.text(t)] }
            case "message_delta":
                count(json["usage"])
                let cost = Event.cost((Double(input) * ClaudeClient.inputPrice + Double(output) * ClaudeClient.outputPrice) / 1_000_000)
                switch (json["delta"] as? [String: Any])?["stop_reason"] as? String {
                case "refusal": throw Failure.declined
                case "max_tokens": throw Failure.tooLong
                default: return [cost]
                }
            case "error":
                let e = json["error"] as? [String: Any]
                throw (e?["type"] as? String) == "overloaded_error" ? Failure.busy : Failure.other((e?["message"] as? String).map { String($0.prefix(140)) } ?? "")
            default: break
            }
            return []
        }
    }
}
