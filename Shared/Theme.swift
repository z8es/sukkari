import SwiftUI

/// Off-white paper, one ink, and a muted colour per state. Colour never carries a state alone:
/// every use sits beside a word, a number or an arrow.
enum Theme {
    static let paper = Color(red: 0.969, green: 0.961, blue: 0.937)
    static let card = Color(red: 0.992, green: 0.988, blue: 0.976)
    static let ink = Color(red: 0.165, green: 0.180, blue: 0.169)
    static let soft = Color(red: 0.373, green: 0.384, blue: 0.357)
    static let line = Color(red: 0.867, green: 0.851, blue: 0.808)
    static let land = Color(red: 0.106, green: 0.506, blue: 0.388)
    static let low = Color(red: 0.561, green: 0.184, blue: 0.247)
    static let high = Color(red: 0.710, green: 0.522, blue: 0.102)
    static let dose = Color(red: 0.173, green: 0.388, blue: 0.624)

    static func tint(_ zone: Zone?) -> Color {
        switch zone {
        case .inRange: return land
        case .low: return low
        case .high: return high
        case nil: return soft
        }
    }

    enum Weight: String { case regular = "Regular", medium = "Medium", bold = "Bold" }

    static func sans(_ size: CGFloat, _ weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("thmanyahsans-\(weight.rawValue)", size: size, relativeTo: style)
    }

    static func fixed(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .custom("thmanyahsans-\(weight.rawValue)", fixedSize: size)
    }

    static func number(_ size: CGFloat) -> Font { .custom("thmanyahserifdisplay-Bold", fixedSize: size) }
}

/// One or two arrows, as on the Dexcom screen.
struct TrendArrow: View {
    let trend: Trend?
    var size: CGFloat = 24
    var color: Color = Theme.ink

    var body: some View {
        HStack(spacing: size * 0.02) {
            if let trend {
                Image(systemName: trend.symbol)
                if trend.isDouble { Image(systemName: trend.symbol) }
            }
        }
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(color)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel(trend?.label ?? "")
    }
}
