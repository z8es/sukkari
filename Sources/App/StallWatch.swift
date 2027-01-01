import Foundation

/// Notices when the screen stops answering for three seconds or more, and keeps when it was and what was being done,
/// so that a freeze explains itself the next time Claude looks. Runs only while the app is in front.
final class StallWatch {
    static let shared = StallWatch()
    private static let key = "stalls"
    private let queue = DispatchQueue(label: "stall", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var isAsked = false, seconds = 0, doing = "opening"

    /// The last few, oldest first.
    static var kept: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    func note(_ what: String) { queue.async { self.doing = what } }

    func watch(_ on: Bool) {
        queue.async {
            self.timer?.cancel(); self.timer = nil; self.isAsked = false
            guard on else { return }
            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now() + 1, repeating: 1)
            t.setEventHandler { [weak self] in self?.tick() }
            self.timer = t
            t.resume()
        }
    }

    private func tick() {
        if isAsked {
            seconds += 1
            if seconds >= 3 { keep() }
            return
        }
        isAsked = true; seconds = 0
        DispatchQueue.main.async { self.queue.async { self.isAsked = false } }
    }

    /// Written while it lasts: a frozen app is usually closed by hand, and then there is no later.
    private func keep() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd HH:mm:ss"
        var all = Self.kept
        if seconds > 3, !all.isEmpty { all.removeLast() }
        all.append("\(f.string(from: Date().addingTimeInterval(-Double(seconds)))) for \(seconds) s, \(doing)")
        UserDefaults.standard.set(Array(all.suffix(5)), forKey: Self.key)
    }
}
