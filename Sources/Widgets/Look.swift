import SwiftUI
import WidgetKit

/// The colours a widget draws with. The phone shows the same widget on its paper, on StandBy's black without the paper,
/// and on the Lock Screen or a tinted Home Screen in one single tone.
struct Look: Equatable {
    var ink: Color
    var soft: Color
    var line: Color
    var track: Color
    var land: Color
    var low: Color
    var high: Color
    var dose: Color
    /// Around a mark that sits on another mark.
    var halo: Color
    var onButton: Color
    /// Time in range is drawn quietly, so that the rest stands out.
    var calm: Double
    /// Everything comes out in one colour, so only opacity tells things apart.
    var oneTone = false

    static let paper = Look(ink: Theme.ink, soft: Theme.soft, line: Theme.line, track: Color(red: 0.906, green: 0.890, blue: 0.847), land: Theme.land, low: Theme.low, high: Theme.high,
                            dose: Theme.dose, halo: Theme.paper, onButton: .white, calm: 0.42)
    static let night = Look(ink: Theme.paper, soft: Color(red: 0.725, green: 0.714, blue: 0.675), line: Color(red: 0.227, green: 0.231, blue: 0.220), track: Color(red: 0.149, green: 0.153, blue: 0.145),
                            land: Color(red: 0.435, green: 0.765, blue: 0.647), low: Color(red: 0.898, green: 0.537, blue: 0.604), high: Color(red: 0.878, green: 0.706, blue: 0.333),
                            dose: Color(red: 0.553, green: 0.725, blue: 0.918), halo: .black, onButton: .black, calm: 0.6)
    static let glass = Look(ink: .primary, soft: .primary.opacity(0.75), line: .primary.opacity(0.28), track: .primary.opacity(0.16), land: .primary, low: .primary, high: .primary.opacity(0.72),
                            dose: .primary, halo: .clear, onButton: .primary, calm: 0.42, oneTone: true)

    func tint(_ zone: Zone?) -> Color {
        switch zone {
        case .inRange: return land
        case .low: return low
        case .high: return high
        case nil: return soft
        }
    }

    /// The same three zones as areas rather than marks.
    func area(_ zone: Zone) -> Color {
        switch zone {
        case .inRange: return land.opacity(calm)
        case .low: return low
        case .high: return oneTone ? high : high.opacity(0.8)
        }
    }

    /// In one tone a solid button would swallow its own label.
    var button: Color { oneTone ? .primary.opacity(0.24) : dose }
    var key: Color { oneTone ? .primary.opacity(0.14) : dose.opacity(self == .night ? 0.2 : 0.12) }
}

private struct ForcedLook: EnvironmentKey { static let defaultValue: Look? = nil }

extension EnvironmentValues {
    /// Set where the background is known, as on the live card, and in the pictures.
    var forcedLook: Look? {
        get { self[ForcedLook.self] }
        set { self[ForcedLook.self] = newValue }
    }

    var look: Look {
        if let forcedLook { return forcedLook }
        if widgetRenderingMode != .fullColor { return .glass }
        return showsWidgetContainerBackground ? .paper : .night
    }
}
