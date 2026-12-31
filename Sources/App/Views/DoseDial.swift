import SwiftUI
import AudioToolbox

/// The dose wheel. It moves like the dial on an insulin pen: it rests firmly on each unit, resists, then
/// clicks over to the next one, so a number is never left between two.
struct DoseDial: View {
    @Binding var units: Int
    var range: ClosedRange<Int> = DosePad.range
    /// True while a finger turns it, so that the page around it can hold still.
    @Binding var isTurning: Bool
    @GestureState private var isHeld = false

    @State private var position: Double
    @State private var base: Double?
    @State private var coast: Task<Void, Never>?
    @State private var height: CGFloat = 150
    @State private var click = UIImpactFeedbackGenerator(style: .rigid)
    @State private var clunk = UIImpactFeedbackGenerator(style: .heavy)

    /// Finger travel for one unit.
    private let notch = 30.0
    private let row = 46.0

    init(units: Binding<Int>, range: ClosedRange<Int> = DosePad.range, isTurning: Binding<Bool> = .constant(false)) {
        _units = units
        _isTurning = isTurning
        self.range = range
        _position = State(initialValue: Double(units.wrappedValue))
    }

    /// Holds the drawn wheel near a whole unit for most of the travel, then lets it jump.
    static func detent(_ p: Double) -> Double {
        let k = p.rounded(), f = p - k
        return k + (f < 0 ? -1 : 1) * 0.5 * pow(abs(2 * f), 2.8)
    }

    /// How many units a flick adds after the finger leaves. Only a real flick does: a finger lifted while still moving a little
    /// must leave the number it was on.
    static func coasting(from end: Double, toward predicted: Double, notch: Double) -> Int {
        let extra = (end - predicted) / notch * 0.32
        return abs(extra) < 1.5 ? 0 : Int(min(max(extra, -8), 8).rounded())
    }

    var body: some View {
        let shown = Self.detent(position)
        ZStack {
            ForEach(Array(range), id: \.self) { n in
                let away = Double(n) - shown
                if abs(away) < 2.4 {
                    let near = max(0, 1 - abs(away))
                    Text("\(n)")
                        .font(Theme.number(26 + 34 * near))
                        .foregroundStyle(near > 0.5 ? Theme.ink : Theme.soft)
                        .opacity(abs(away) < 0.5 ? 1 : max(0.14, 0.85 - abs(away) * 0.36))
                        .offset(y: away * row)
                }
            }
            scale(shown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.24), .init(color: .black, location: 0.76), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .overlay {
            VStack(spacing: 58) {
                Rectangle().frame(height: 1.5)
                Rectangle().frame(height: 1.5)
            }
            .foregroundStyle(Theme.dose.opacity(0.55))
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .highPriorityGesture(drag)
        .background { GeometryReader { g in Color.clear.onAppear { height = g.size.height }.onChange(of: g.size.height) { height = $1 } } }
        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
            guard coast == nil else { return }
            let away = tap.location.y - height / 2
            if abs(away) > 26 { nudge(away < 0 ? -1 : 1) }
        })
        .onChange(of: isHeld) { _, held in
            isTurning = held
            // The system took the finger away before it was lifted: rest on the number that is showing.
            if !held, base != nil { base = nil; withAnimation(.snappy(duration: 0.16)) { position = Double(units) } }
        }
        .onChange(of: units) { _, new in
            if base == nil, coast == nil, Int(position.rounded()) != new { withAnimation(.snappy(duration: 0.22)) { position = Double(new) } }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("عدد الوحدات")
        .accessibilityValue("\(units)")
        .accessibilityAdjustableAction { nudge($0 == .increment ? 1 : -1) }
    }

    /// The printed scale beside the numbers; it turns with them.
    private func scale(_ shown: Double) -> some View {
        Canvas { context, size in
            for n in range where abs(Double(n) - shown) < 2.6 {
                let y = size.height / 2 + (Double(n) - shown) * row
                let length: CGFloat = n % 5 == 0 ? 16 : 9
                for x in [0, size.width - length] {
                    context.fill(Path(CGRect(x: x, y: y - 1, width: length, height: 2)), with: .color(Theme.dose.opacity(n % 5 == 0 ? 0.8 : 0.4)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { g in
                if base == nil {
                    coast?.cancel()
                    coast = nil
                    base = position.rounded()
                    click.prepare()
                }
                let raw = (base ?? position) - g.translation.height / notch
                let low = Double(range.lowerBound), high = Double(range.upperBound)
                position = raw < low ? low - tanh(low - raw) * 0.4 : raw > high ? high + tanh(raw - high) * 0.4 : raw
                settle(Int(min(max(raw, low), high).rounded()))
            }
            .onEnded { g in
                base = nil
                roll(by: Self.coasting(from: g.translation.height, toward: g.predictedEndTranslation.height, notch: notch))
            }
    }

    private func settle(_ n: Int) {
        guard n != units else { return }
        units = n
        if n % 5 == 0 { clunk.impactOccurred(intensity: 0.9) } else { click.impactOccurred(intensity: 1) }
        click.prepare()
        AudioServicesPlaySystemSound(1157)
    }

    private func nudge(_ by: Int) {
        let next = min(max(units + by, range.lowerBound), range.upperBound)
        settle(next)
        withAnimation(.snappy(duration: 0.14)) { position = Double(next) }
    }

    /// A flick keeps clicking, slower and slower, one whole unit at a time.
    private func roll(by steps: Int) {
        coast = Task { @MainActor in
            let way = steps < 0 ? -1 : 1
            for i in 0..<abs(steps) {
                if Task.isCancelled { return }
                let next = units + way
                guard range.contains(next) else { break }
                settle(next)
                withAnimation(.snappy(duration: 0.08)) { position = Double(next) }
                try? await Task.sleep(for: .milliseconds(34 + 22 * i))
            }
            if Task.isCancelled { return }
            withAnimation(.snappy(duration: 0.16, extraBounce: 0.12)) { position = Double(units) }
            coast = nil
        }
    }
}
