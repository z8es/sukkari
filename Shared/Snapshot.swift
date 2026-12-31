import Foundation
import Security

/// What the widgets show, written by the app after every reading.
struct Snapshot: Codable, Equatable {
    struct Point: Codable, Equatable, Hashable { var t: Date; var v: Int }
    struct Ahead: Codable, Equatable, Hashable { var t: Date; var mid: Int; var low: Int; var high: Int }

    var mgdl: Int?
    var rate: Double?
    var date: Date?
    var history: [Point] = []
    var ahead: [Ahead] = []
    /// Chance of a low within the hour, 0 to 1, and whether the app counts that as a warning.
    var lowHour: Double?
    var lowAhead = false
    var doses: [Dose] = []
    var usualUnits = 4
    var doseMinutes = 180
    /// Today since midnight, and its line by the quarter hour with 0 where there is no reading.
    var today: DayStrip?
    var line: [Int] = []
    /// Chance of a low before 8 am, between 9 pm and 4 am, and how many of the recent nights held one.
    var nightRisk: Double?
    var nights = 0
    var nightsWithLow = 0
    var sensorStart: Date?
    var sensorEnd: Date?

    var trend: Trend? { Trend(rate: rate) }
    var inHalfHour: Int? { ahead.count > 5 ? ahead[5].mid : ahead.last?.mid }

    func isLive(at now: Date) -> Bool { date.map { ReadingLog.isLive($0, now: now) } ?? false }

    /// Doses still inside their working time, oldest first.
    func activeDoses(at now: Date) -> [Dose] {
        doses.filter { $0.date <= now.addingTimeInterval(60) && now < $0.date.addingTimeInterval(Double(doseMinutes) * 60) }
    }

    func activeDose(at now: Date) -> Dose? { activeDoses(at: now).last }

    static let empty = Snapshot()

    /// Invented, for the widget gallery before there is any history.
    static var sample: Snapshot {
        let now = Date(), midnight = Calendar.current.startOfDay(for: now)
        let values = [132, 138, 146, 155, 161, 166, 168, 167, 163, 158, 151, 145, 140, 136, 133, 129, 126, 124, 121, 119, 118, 116, 115, 114, 113, 113, 112, 112]
        var s = Snapshot(mgdl: 112, rate: -0.2, date: now.addingTimeInterval(-60))
        for (i, v) in values.enumerated() {
            let back = TimeInterval(values.count - 1 - i) * 300 + 60
            s.history.append(Point(t: now.addingTimeInterval(-back), v: v))
        }
        for i in 1...12 {
            let t = now.addingTimeInterval(TimeInterval(i) * 300 - 60)
            s.ahead.append(Ahead(t: t, mid: 112 - i / 2, low: 112 - i * 4, high: 112 + i * 4))
        }
        s.lowHour = 0.06
        s.doses = [Dose(date: now.addingTimeInterval(-95 * 60), units: 6)]
        s.usualUnits = 6
        let passed = max(1, Int(now.timeIntervalSince(midnight) / 900) + 1)
        s.today = Almanac.sampleDay(midnight, seed: 3, quarters: passed, doses: 3, units: 17)
        s.line = Array(Almanac.sampleLine(seed: 3).prefix(passed))
        s.nightRisk = 0.2
        s.nights = 28
        s.nightsWithLow = 4
        s.sensorStart = now.addingTimeInterval(-6.4 * 86400)
        s.sensorEnd = now.addingTimeInterval(3.6 * 86400)
        return s
    }
}

/// The small store the app and its widgets share. It lives in the phone's keychain, in a group that belongs
/// to these two alone: nothing to register at Apple, never leaves this phone, readable once it has been
/// unlocked after a restart. Unsigned builds have no keychain, so there it falls back to files.
enum SharedBox {
    static let dialURL = URL(string: "sukkari://dose")!
    static let insightsURL = URL(string: "sukkari://insights")!

    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.z8es.sukkari.shared", kSecAttrAccount as String: name]
    }

    private static func file(_ name: String) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("shared", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name + ".json")
    }

    static func load<T: Decodable>(_ name: String, as type: T.Type = T.self) -> T? {
        var q = query(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let data = SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess ? item as? Data : try? Data(contentsOf: file(name))
        return data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func store<T: Encodable>(_ value: T?, _ name: String) {
        guard let value, let data = try? JSONEncoder().encode(value) else {
            SecItemDelete(query(name) as CFDictionary)
            try? FileManager.default.removeItem(at: file(name))
            return
        }
        var code = SecItemUpdate(query(name) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if code == errSecItemNotFound {
            var q = query(name)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            code = SecItemAdd(q as CFDictionary, nil)
        }
        if code != errSecSuccess { try? data.write(to: file(name), options: .atomic) }
    }

    // MARK: What the widgets show

    static func write(_ s: Snapshot) { store(s, "snapshot") }
    static func write(_ a: Almanac) { store(a, "almanac") }
    static func almanac() -> Almanac { load("almanac") ?? .empty }

    /// The snapshot, with any dose a widget has logged that the app has not collected yet.
    static func read() -> Snapshot {
        var s = load("snapshot", as: Snapshot.self) ?? .empty
        let waiting = inbox().filter { w in !s.doses.contains { $0.id == w.id } }
        if !waiting.isEmpty { s.doses = (s.doses + waiting).sorted { $0.date < $1.date } }
        return s
    }

    // MARK: Doses logged outside the app

    static func inbox() -> [Dose] { load("inbox") ?? [] }
    static func put(_ dose: Dose) { store(inbox() + [dose], "inbox") }
    static func remove(_ id: UUID) {
        let all = inbox(), left = all.filter { $0.id != id }
        if left.count != all.count { store(left.isEmpty ? nil : left, "inbox") }
    }
}

/// The number on the widget's small keypad. It goes back to the usual dose after ten minutes.
enum DosePad {
    static let range = 1...40

    private struct Pad: Codable { var units: Int; var at: Date }
    private struct Saved: Codable { var id: UUID; var at: Date }

    static func current(usual: Int, now: Date = Date()) -> Int {
        guard let pad = SharedBox.load("pad", as: Pad.self), now.timeIntervalSince(pad.at) < 600 else { return clamp(usual) }
        return clamp(pad.units)
    }

    static func step(_ by: Int) { SharedBox.store(Pad(units: clamp(current(usual: SharedBox.read().usualUnits) + by), at: Date()), "pad") }
    static func clear() { SharedBox.store(Pad?.none, "pad") }
    static func clamp(_ n: Int) -> Int { min(max(n, range.lowerBound), range.upperBound) }

    /// The dose that can still be taken back from the widget.
    static func remember(_ dose: Dose) { SharedBox.store(Saved(id: dose.id, at: dose.date), "saved") }
    static func undoable(now: Date = Date()) -> UUID? {
        guard let saved = SharedBox.load("saved", as: Saved.self), now.timeIntervalSince(saved.at) < 300 else { return nil }
        return saved.id
    }
    static func forget() { SharedBox.store(Saved?.none, "saved") }
}

/// Where a dose from outside the app goes. Inside the app's own process it is saved at once, with its
/// reminder; if the system runs the button elsewhere it waits in the shared folder.
enum DoseGate {
    static var save: (Dose) -> Void = { SharedBox.put($0) }
    static var remove: (UUID) -> Void = { SharedBox.remove($0) }
    static var openDial: () -> Void = {}
}
