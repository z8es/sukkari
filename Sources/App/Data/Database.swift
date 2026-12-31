import Foundation
import SQLite3

/// Everything the app remembers, in one SQLite file on the phone. Every value is bound, never pasted into SQL.
/// Used from the main thread only.
final class Database {
    enum Failure: Error { case open(String), query(String) }

    struct SavedAlert: Identifiable, Equatable {
        var id: String
        var date: Date
        var kind: String
        var title: String
        var body: String
        var mgdl: Int?
    }

    struct Lab: Identifiable, Equatable {
        var date: Date
        var a1c: Double
        var id: Date { date }
    }

    /// Something worth keeping about this person's food and habits, in their words or Claude's.
    struct Note: Identifiable, Equatable {
        var id: String
        var date: Date
        var text: String
    }

    struct ChatLine: Identifiable, Equatable {
        var id: String
        var date: Date
        var fromUser: Bool
        var text: String
    }

    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// `url` nil keeps everything in memory, for tests and previews.
    init(url: URL?) throws {
        if let url {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url?.path ?? ":memory:", &db, flags, nil) == SQLITE_OK else { throw Failure.open(message) }
        sqlite3_busy_timeout(db, 2000)
        try run("PRAGMA journal_mode = WAL")
        try run("""
        CREATE TABLE IF NOT EXISTS readings (t INTEGER PRIMARY KEY, mgdl INTEGER NOT NULL, rate REAL) WITHOUT ROWID
        """)
        try run("CREATE TABLE IF NOT EXISTS doses (id TEXT PRIMARY KEY, t INTEGER NOT NULL, units INTEGER NOT NULL, source INTEGER NOT NULL)")
        try run("CREATE INDEX IF NOT EXISTS doses_t ON doses (t)")
        try run("CREATE TABLE IF NOT EXISTS alerts (id TEXT PRIMARY KEY, t INTEGER NOT NULL, kind TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, mgdl INTEGER)")
        try run("CREATE TABLE IF NOT EXISTS labs (t INTEGER PRIMARY KEY, a1c REAL NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS chat (id TEXT PRIMARY KEY, t REAL NOT NULL, user INTEGER NOT NULL, text TEXT NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS notes (id TEXT PRIMARY KEY, t REAL NOT NULL, text TEXT NOT NULL)")
        try run("""
        CREATE TABLE IF NOT EXISTS meals (id TEXT PRIMARY KEY, t INTEGER NOT NULL, name TEXT NOT NULL, carbs INTEGER NOT NULL, guessed INTEGER NOT NULL,
        fat INTEGER NOT NULL, protein INTEGER NOT NULL, dose TEXT, later INTEGER NOT NULL, later_at INTEGER)
        """)
        // Added in 0.6.1; the statement fails quietly where it is there already.
        _ = try? run("ALTER TABLE meals ADD COLUMN fast INTEGER NOT NULL DEFAULT 0")
        try run("CREATE INDEX IF NOT EXISTS meals_t ON meals (t)")
        try run("CREATE TABLE IF NOT EXISTS judged (t INTEGER PRIMARY KEY, until INTEGER NOT NULL, pressed INTEGER NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS expected (id TEXT PRIMARY KEY, t INTEGER NOT NULL, start INTEGER NOT NULL, claude TEXT NOT NULL, phone TEXT NOT NULL, low INTEGER, why TEXT NOT NULL)")
    }

    deinit { sqlite3_close_v2(db) }

    private var message: String { db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "unknown" }

    private enum Value { case int(Int64), real(Double), text(String), null }

    @discardableResult
    private func run(_ sql: String, _ values: [Value] = [], row: ((OpaquePointer) -> Void)? = nil) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw Failure.query(message) }
        defer { sqlite3_finalize(statement) }
        try bind(values, to: statement)
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: row?(statement)
            case SQLITE_DONE: return Int(sqlite3_changes(db))
            default: throw Failure.query(message)
            }
        }
    }

    private func bind(_ values: [Value], to statement: OpaquePointer) throws {
        for (i, value) in values.enumerated() {
            let at = Int32(i + 1), code: Int32
            switch value {
            case .int(let v): code = sqlite3_bind_int64(statement, at, v)
            case .real(let v): code = sqlite3_bind_double(statement, at, v)
            case .text(let v): code = sqlite3_bind_text(statement, at, v, -1, Self.transient)
            case .null: code = sqlite3_bind_null(statement, at)
            }
            guard code == SQLITE_OK else { throw Failure.query(message) }
        }
    }

    private func transaction(_ work: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do { try work(); try run("COMMIT") } catch { _ = try? run("ROLLBACK"); throw error }
    }

    private static func stamp(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970.rounded()) }
    private static func date(_ s: OpaquePointer, _ c: Int32) -> Date { Date(timeIntervalSince1970: Double(sqlite3_column_int64(s, c))) }
    private static func text(_ s: OpaquePointer, _ c: Int32) -> String { sqlite3_column_text(s, c).map { String(cString: $0) } ?? "" }

    // MARK: Readings

    /// Adds readings that are not here yet. Two within two minutes are the same reading.
    @discardableResult
    func add(_ readings: [GlucoseReading]) throws -> Int {
        var added = 0
        try transaction {
            var statement: OpaquePointer?
            let sql = "INSERT INTO readings (t, mgdl, rate) SELECT ?1, ?2, ?3 WHERE NOT EXISTS (SELECT 1 FROM readings WHERE t > ?1 - 120 AND t < ?1 + 120)"
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw Failure.query(message) }
            defer { sqlite3_finalize(statement) }
            for r in readings where (20...600).contains(r.mgdl) {
                try bind([.int(Self.stamp(r.date)), .int(Int64(r.mgdl)), r.rate.map { .real($0) } ?? .null], to: statement)
                guard sqlite3_step(statement) == SQLITE_DONE else { throw Failure.query(message) }
                added += Int(sqlite3_changes(db))
                sqlite3_reset(statement)
            }
        }
        return added
    }

    /// Leaves out what he has called pressure on the sensor, with its edges.
    private static let unpressed = " AND NOT EXISTS (SELECT 1 FROM judged j WHERE j.pressed = 1 AND readings.t BETWEEN j.t - \(Int(Judgement.edge)) AND j.until + \(Int(Judgement.edge)))"

    /// `honest` leaves out pressed lows, for statistics. The chart, the alerts and the learning read everything.
    func readings(from: Date, to: Date = .distantFuture, honest: Bool = false) throws -> [GlucoseReading] {
        var out: [GlucoseReading] = []
        try run("SELECT t, mgdl, rate FROM readings WHERE t >= ? AND t <= ?\(honest ? Self.unpressed : "") ORDER BY t", [.int(Self.stamp(from)), .int(Self.stamp(min(to, Date(timeIntervalSince1970: 1e11))))]) { s in
            out.append(GlucoseReading(date: Self.date(s, 0), mgdl: Int(sqlite3_column_int64(s, 1)),
                                      rate: sqlite3_column_type(s, 2) == SQLITE_NULL ? nil : sqlite3_column_double(s, 2)))
        }
        return out
    }

    /// Three months of readings summed up where they lie, fast enough to repeat with every reading.
    func stats(from: Date, to: Date) throws -> Stats {
        var out = Stats([])
        let sql = """
        SELECT COUNT(*), SUM(mgdl), SUM(mgdl * mgdl), SUM(mgdl < 54), SUM(mgdl >= 54 AND mgdl < 70), SUM(mgdl >= 70 AND mgdl <= 180),
               SUM(mgdl > 180 AND mgdl <= 250), SUM(mgdl > 250) FROM readings WHERE t >= ? AND t <= ?\(Self.unpressed)
        """
        try run(sql, [.int(Self.stamp(from)), .int(Self.stamp(to))]) { s in
            out = Stats(count: Int(sqlite3_column_int64(s, 0)), sum: sqlite3_column_double(s, 1), squares: sqlite3_column_double(s, 2),
                        zones: (3...7).map { Int(sqlite3_column_int64(s, $0)) })
        }
        return out
    }

    func firstReading() throws -> Date? {
        var d: Date?
        try run("SELECT t FROM readings ORDER BY t LIMIT 1") { d = Self.date($0, 0) }
        return d
    }

    // MARK: Doses

    func save(_ dose: Dose) throws {
        try run("INSERT INTO doses (id, t, units, source) VALUES (?, ?, ?, ?) ON CONFLICT (id) DO UPDATE SET t = excluded.t, units = excluded.units",
                [.text(dose.id.uuidString), .int(Self.stamp(dose.date)), .int(Int64(dose.units)), .int(Int64(dose.source.rawValue))])
    }

    /// Imported doses: one at the same minute with the same units is the same dose, and so is one logged here within a quarter of an hour of it,
    /// since a dose written down in two apps is rarely written down in the same minute.
    func importDoses(_ doses: [Dose]) throws -> Int {
        var added = 0
        try transaction {
            for d in doses {
                added += try run("INSERT INTO doses (id, t, units, source) SELECT ?1, ?2, ?3, ?4 WHERE NOT EXISTS (SELECT 1 FROM doses WHERE units = ?3 AND ABS(t - ?2) < CASE source WHEN 2 THEN 90 ELSE 900 END)",
                                 [.text(d.id.uuidString), .int(Self.stamp(d.date)), .int(Int64(d.units)), .int(Int64(d.source.rawValue))])
            }
        }
        return added
    }

    func delete(dose id: UUID) throws { try run("DELETE FROM doses WHERE id = ?", [.text(id.uuidString)]) }

    func doses(from: Date) throws -> [Dose] {
        var out: [Dose] = []
        try run("SELECT id, t, units, source FROM doses WHERE t >= ? ORDER BY t", [.int(Self.stamp(from))]) { s in
            guard let id = UUID(uuidString: Self.text(s, 0)) else { return }
            out.append(Dose(id: id, date: Self.date(s, 1), units: Int(sqlite3_column_int64(s, 2)),
                            source: Dose.Source(rawValue: Int(sqlite3_column_int64(s, 3))) ?? .app))
        }
        return out
    }

    // MARK: Meals and notes

    func save(_ m: Meal) throws {
        try run("INSERT OR REPLACE INTO meals (id, t, name, carbs, guessed, fat, protein, dose, later, later_at, fast) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                [.text(m.id.uuidString), .int(Self.stamp(m.date)), .text(m.name), .int(Int64(m.carbs)), .int(Int64(m.guessed)), .int(Int64(m.fat)), .int(Int64(m.protein)),
                 m.dose.map { .text($0.uuidString) } ?? .null, .int(Int64(m.later)), m.laterAt.map { .int(Self.stamp($0)) } ?? .null, .int(m.isFast ? 1 : 0)])
    }

    func delete(meal id: UUID) throws { try run("DELETE FROM meals WHERE id = ?", [.text(id.uuidString)]) }

    func labsAndAlerts(from: Date) throws -> (labs: [Lab], alerts: [SavedAlert]) { (try labs(), try alerts(from: from)) }

    func meals(from: Date) throws -> [Meal] {
        var out: [Meal] = []
        try run("SELECT id, t, name, carbs, guessed, fat, protein, dose, later, later_at, fast FROM meals WHERE t >= ? ORDER BY t", [.int(Self.stamp(from))]) { s in
            guard let id = UUID(uuidString: Self.text(s, 0)) else { return }
            func n(_ c: Int32) -> Int { Int(sqlite3_column_int64(s, c)) }
            out.append(Meal(id: id, date: Self.date(s, 1), name: Self.text(s, 2), carbs: n(3), guessed: n(4), fat: n(5), protein: n(6),
                            dose: UUID(uuidString: Self.text(s, 7)), later: n(8), laterAt: sqlite3_column_type(s, 9) == SQLITE_NULL ? nil : Self.date(s, 9), isFast: n(10) == 1))
        }
        return out
    }

    func save(_ n: Note) throws { try run("INSERT OR REPLACE INTO notes (id, t, text) VALUES (?, ?, ?)", [.text(n.id), .real(n.date.timeIntervalSince1970), .text(n.text)]) }
    func delete(note id: String) throws { try run("DELETE FROM notes WHERE id = ?", [.text(id)]) }

    func notes() throws -> [Note] {
        var out: [Note] = []
        try run("SELECT id, t, text FROM notes ORDER BY t") { out.append(Note(id: Self.text($0, 0), date: Date(timeIntervalSince1970: sqlite3_column_double($0, 1)), text: Self.text($0, 2))) }
        return out
    }

    // MARK: Lows he has sorted, and what Claude expected

    func save(_ j: Judgement) throws {
        try forget(low: j.start)
        try run("INSERT OR REPLACE INTO judged (t, until, pressed) VALUES (?, ?, ?)", [.int(Self.stamp(j.start)), .int(Self.stamp(j.end)), .int(j.isPressed ? 1 : 0)])
    }

    func forget(low start: Date) throws { try run("DELETE FROM judged WHERE ABS(t - ?) <= ?", [.int(Self.stamp(start)), .int(Int64(Judgement.near))]) }

    func judgements() throws -> [Judgement] {
        var out: [Judgement] = []
        try run("SELECT t, until, pressed FROM judged ORDER BY t") { out.append(Judgement(start: Self.date($0, 0), end: Self.date($0, 1), isPressed: sqlite3_column_int64($0, 2) == 1)) }
        return out
    }

    private static func pack(_ p: [Int: Int]) -> String { p.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",") }
    private static func unpack(_ s: String) -> [Int: Int] {
        Dictionary(s.split(separator: ",").compactMap { part in let n = part.split(separator: ":").compactMap { Int($0) }; return n.count == 2 ? (n[0], n[1]) : nil }, uniquingKeysWith: { $1 })
    }

    func save(_ e: Expected) throws {
        try run("INSERT OR REPLACE INTO expected (id, t, start, claude, phone, low, why) VALUES (?, ?, ?, ?, ?, ?, ?)",
                [.text(e.id), .int(Self.stamp(e.date)), .int(Int64(e.start)), .text(Self.pack(e.path)), .text(Self.pack(e.phone)), e.low.map { .int(Int64($0)) } ?? .null, .text(e.why)])
    }

    /// Oldest first.
    func expected(from: Date) throws -> [Expected] {
        var out: [Expected] = []
        try run("SELECT id, t, start, claude, phone, low, why FROM expected WHERE t >= ? ORDER BY t", [.int(Self.stamp(from))]) { s in
            out.append(Expected(id: Self.text(s, 0), date: Self.date(s, 1), start: Int(sqlite3_column_int64(s, 2)), path: Self.unpack(Self.text(s, 3)), phone: Self.unpack(Self.text(s, 4)),
                                low: sqlite3_column_type(s, 5) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, 5)), why: Self.text(s, 6)))
        }
        return out
    }

    // MARK: Alerts, lab results, conversation

    func save(_ a: SavedAlert) throws {
        try run("INSERT OR REPLACE INTO alerts (id, t, kind, title, body, mgdl) VALUES (?, ?, ?, ?, ?, ?)",
                [.text(a.id), .int(Self.stamp(a.date)), .text(a.kind), .text(a.title), .text(a.body), a.mgdl.map { .int(Int64($0)) } ?? .null])
    }

    func alerts(from: Date) throws -> [SavedAlert] {
        var out: [SavedAlert] = []
        try run("SELECT id, t, kind, title, body, mgdl FROM alerts WHERE t >= ? ORDER BY t DESC", [.int(Self.stamp(from))]) { s in
            out.append(SavedAlert(id: Self.text(s, 0), date: Self.date(s, 1), kind: Self.text(s, 2), title: Self.text(s, 3), body: Self.text(s, 4),
                                  mgdl: sqlite3_column_type(s, 5) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, 5))))
        }
        return out
    }

    func save(_ lab: Lab) throws { try run("INSERT OR REPLACE INTO labs (t, a1c) VALUES (?, ?)", [.int(Self.stamp(lab.date)), .real(lab.a1c)]) }
    func delete(lab date: Date) throws { try run("DELETE FROM labs WHERE t = ?", [.int(Self.stamp(date))]) }

    func labs() throws -> [Lab] {
        var out: [Lab] = []
        try run("SELECT t, a1c FROM labs ORDER BY t DESC") { out.append(Lab(date: Self.date($0, 0), a1c: sqlite3_column_double($0, 1))) }
        return out
    }

    func save(_ line: ChatLine) throws {
        try run("INSERT OR REPLACE INTO chat (id, t, user, text) VALUES (?, ?, ?, ?)",
                [.text(line.id), .real(line.date.timeIntervalSince1970), .int(line.fromUser ? 1 : 0), .text(line.text)])
    }

    func chat(limit: Int = 60) throws -> [ChatLine] {
        var out: [ChatLine] = []
        try run("SELECT id, t, user, text FROM chat ORDER BY t DESC LIMIT ?", [.int(Int64(limit))]) { s in
            out.append(ChatLine(id: Self.text(s, 0), date: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
                                fromUser: sqlite3_column_int64(s, 2) == 1, text: Self.text(s, 3)))
        }
        return out.reversed()
    }

    func clearChat() throws { try run("DELETE FROM chat") }
}
