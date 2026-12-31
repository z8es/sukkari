import Foundation

/// Reads the CSV that Dexcom Clarity exports: past readings and logged rapid-acting doses.
enum ClarityFile {
    struct Contents: Equatable {
        var readings: [GlucoseReading] = []
        var doses: [Dose] = []
    }

    enum Failure: LocalizedError {
        case notClarity
        var errorDescription: String? { "هذا ليس ملف CSV من Dexcom Clarity." }
    }

    static func parse(_ text: String, timeZone: TimeZone = .current) throws -> Contents {
        let rows = text.replacingOccurrences(of: "\u{FEFF}", with: "").split(whereSeparator: \.isNewline)
        guard let header = rows.first.map({ fields($0) }) else { throw Failure.notClarity }
        func column(_ names: String...) -> Int? { header.firstIndex { h in names.contains { h.lowercased().hasPrefix($0) } } }
        guard let time = column("timestamp"), let type = column("event type"), let subtype = column("event subtype"),
              let glucose = column("glucose value") else { throw Failure.notClarity }
        let insulin = column("insulin value")
        let mmol = header[glucose].lowercased().contains("mmol")

        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = timeZone
        var format: String?
        func date(_ s: String) -> Date? {
            if let format { clock.dateFormat = format; if let d = clock.date(from: s) { return d } }
            for f in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
                clock.dateFormat = f
                if let d = clock.date(from: s) { format = f; return d }
            }
            return nil
        }

        var out = Contents()
        for row in rows.dropFirst() {
            let f = fields(row)
            guard f.count > max(time, type, subtype, glucose), let when = date(f[time]) else { continue }
            switch f[type].lowercased() {
            case "egv":
                let raw = f[glucose]
                let value: Int?
                switch raw.lowercased() {
                case "low": value = 39
                case "high": value = 401
                default: value = Double(raw).map { Int((mmol ? $0 * 18.018 : $0).rounded()) }
                }
                if let value, (39...401).contains(value) { out.readings.append(GlucoseReading(date: when, mgdl: value, rate: nil)) }
            case "insulin":
                guard f[subtype].lowercased().hasPrefix("fast"), let insulin, f.count > insulin,
                      let units = Double(f[insulin]), units >= 0.5, units <= 60 else { continue }
                out.doses.append(Dose(date: when, units: Int(units.rounded()), source: .clarity))
            default: continue
            }
        }
        out.readings.sort { $0.date < $1.date }
        out.doses.sort { $0.date < $1.date }
        return out
    }

    /// One CSV line, honouring quotes.
    static func fields(_ line: Substring) -> [String] {
        var out: [String] = [], field = "", quoted = false
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i], next = line.index(after: i)
            if quoted {
                if c == "\"" {
                    if next < line.endIndex, line[next] == "\"" { field.append("\""); i = line.index(after: next); continue }
                    quoted = false
                } else { field.append(c) }
            } else if c == "\"" { quoted = true } else if c == "," { out.append(field); field = "" } else { field.append(c) }
            i = next
        }
        out.append(field)
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
