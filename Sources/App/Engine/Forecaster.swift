import Foundation

/// A small neural network trained on 2,900 days of readings from public research sets.
/// It turns the last hour into the next hour: a middle path, a likely band, and two risks of going low.
struct Forecaster {
    static let lags = 13
    static let steps = 12
    static let hiddenSize = 32

    struct Output {
        var hidden: [Double]
        var middle: [Double]
        var lower: [Double]
        var upper: [Double]
        var lowSoonLogit: Double
        var lowHourLogit: Double
    }

    private static let input = 14, first = 64, outputs = 38
    private let w1: [Double], b1: [Double], w2: [Double], b2: [Double], w3: [Double], b3: [Double]

    /// `data` is little-endian Float32: weight then bias of each layer, rows first.
    init?(data: Data) {
        let sizes = [Self.first * Self.input, Self.first, Self.hiddenSize * Self.first, Self.hiddenSize,
                     Self.outputs * Self.hiddenSize, Self.outputs]
        guard data.count == sizes.reduce(0, +) * 4 else { return nil }
        let all: [Double] = data.withUnsafeBytes { raw in
            (0..<(raw.count / 4)).map { Double(Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)))) }
        }
        var at = 0
        func take(_ n: Int) -> [Double] { defer { at += n }; return Array(all[at..<at + n]) }
        w1 = take(sizes[0]); b1 = take(sizes[1]); w2 = take(sizes[2]); b2 = take(sizes[3]); w3 = take(sizes[4]); b3 = take(sizes[5])
    }

    static let shared: Forecaster = {
        guard let url = Bundle.main.url(forResource: "forecast", withExtension: "bin"),
              let data = try? Data(contentsOf: url), let f = Forecaster(data: data) else {
            fatalError("forecast.bin is missing or damaged")
        }
        return f
    }()

    private static func layer(_ w: [Double], _ b: [Double], _ x: [Double]) -> [Double] {
        let n = x.count
        return w.withUnsafeBufferPointer { w in
            x.withUnsafeBufferPointer { x in
                b.indices.map { r in
                    var s = b[r]
                    let row = r * n
                    for c in 0..<n { s += w[row + c] * x[c] }
                    return s
                }
            }
        }
    }

    private static func softplus(_ x: Double) -> Double { x > 30 ? x : log1p(exp(x)) }

    /// `window` holds 13 readings, newest first, in mg/dL.
    func run(_ window: [Double]) -> Output {
        precondition(window.count == Self.lags)
        let g = window[0]
        var x = [(g - 120) / 50, min(g, 130) / 30 - 3.3]
        for v in window.dropFirst() { x.append((v - g) / 20) }
        let h = Self.layer(w2, b2, Self.layer(w1, b1, x).map(tanh)).map(tanh)
        let o = Self.layer(w3, b3, h)
        var out = Output(hidden: h, middle: [], lower: [], upper: [], lowSoonLogit: o[36], lowHourLogit: o[37])
        for k in 0..<Self.steps {
            let m = o[k * 3 + 1]
            out.middle.append(g + 20 * m)
            out.lower.append(g + 20 * (m - Self.softplus(o[k * 3])))
            out.upper.append(g + 20 * (m + Self.softplus(o[k * 3 + 2])))
        }
        return out
    }
}

func sigmoid(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
