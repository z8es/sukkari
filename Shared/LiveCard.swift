import ActivityKit
import Foundation

/// The live card on the Lock Screen: the current reading, and the dose countdown while a dose is working.
struct LiveCard: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var mgdl: Int
        var rate: Double?
        var date: Date
        var inHalfHour: Int?
        var lowHour: Double?
        var lowAhead = false
        var units: Int?
        var doseStart: Date?
        var doseEnd: Date?
        /// The last two hours, oldest first, five minutes apart.
        var history: [Int]
    }
}
