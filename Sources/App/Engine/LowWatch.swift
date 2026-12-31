import Foundation

/// Decides when a predicted low is worth a word. The same code runs live and in the replay of past
/// days that picks this person's limit, so what is measured is what is delivered.
struct LowWatch: Codable, Equatable {
    enum Signal: Equatable { case early, soon }

    private var earlyArmed = true
    private var soonArmed = true
    private var run = 0
    private var sinceEarly = 999
    private var sinceSoon = 999

    static let repeatAfter = 18 // readings, 90 minutes

    static func soonThreshold(_ early: Double) -> Double { max(0.5, early + 0.1) }

    mutating func step(glucose: Double, lowHour: Double, lowSoon: Double, threshold: Double) -> Signal? {
        sinceEarly += 1
        sinceSoon += 1
        guard glucose >= 70 else {
            earlyArmed = false; soonArmed = false; run = 0
            return nil
        }
        let soon = Self.soonThreshold(threshold)
        if lowHour < threshold / 2 { earlyArmed = true }
        if lowSoon < soon / 2 { soonArmed = true }
        run = lowHour >= threshold ? run + 1 : 0
        if lowSoon >= soon, soonArmed || sinceSoon >= Self.repeatAfter {
            sinceSoon = 0; sinceEarly = 0; soonArmed = false; earlyArmed = false; run = 0
            return .soon
        }
        if run >= 2, earlyArmed || sinceEarly >= Self.repeatAfter {
            sinceEarly = 0; earlyArmed = false; run = 0
            return .early
        }
        return nil
    }
}
