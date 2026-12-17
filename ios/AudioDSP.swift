// Zsound iOS: Foundation-only 6-band Biquad IIR Equalizer DSP, Mono folddown, soft limiter & Equal-Power Crossfade math.
import Foundation

enum EQPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case flat
    case zsoundBass
    case rap
    case electro
    case pop
    case vocal
    case acoustic
    case night
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flat: return "Plat"
        case .zsoundBass: return "Zsound Bass"
        case .rap: return "Rap / Hip-Hop"
        case .electro: return "Électro"
        case .pop: return "Pop"
        case .vocal: return "Vocal"
        case .acoustic: return "Acoustique"
        case .night: return "Nuit / Doux"
        case .custom: return "Personnalisé"
        }
    }

    /// 6-band target gains in dB for [60 Hz, 150 Hz, 400 Hz, 1 kHz, 2.4 kHz, 15 kHz].
    var bands: [Double] {
        switch self {
        case .flat: return [0, 0, 0, 0, 0, 0]
        case .zsoundBass: return [5.5, 3.5, 0.5, 0, 1.5, 3.0]
        case .rap: return [5.0, 4.0, 1.0, -0.5, 1.5, 2.5]
        case .electro: return [4.5, 3.0, -1.0, 1.0, 3.0, 4.0]
        case .pop: return [-1.0, 1.5, 3.0, 2.5, 1.0, -0.5]
        case .vocal: return [-2.0, -1.0, 2.5, 4.0, 3.0, 1.0]
        case .acoustic: return [2.0, 1.5, 1.0, 2.0, 2.5, 2.0]
        case .night: return [2.5, 1.5, 0.0, -1.5, -2.5, -3.5]
        case .custom: return [0, 0, 0, 0, 0, 0]
        }
    }
}

struct BiquadCoeffs: Sendable {
    let b0: Float
    let b1: Float
    let b2: Float
    let a1: Float
    let a2: Float

    static let identity = BiquadCoeffs(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
}

struct BiquadChannelState: Sendable {
    var z1: [Float] = [0, 0, 0, 0, 0, 0]
    var z2: [Float] = [0, 0, 0, 0, 0, 0]

    mutating func reset() {
        for i in 0..<6 {
            z1[i] = 0
            z2[i] = 0
        }
    }

    @inline(__always)
    mutating func process(_ x: Float, coeffs: [BiquadCoeffs]) -> Float {
        var y = x
        let count = min(6, coeffs.count)
        for i in 0..<count {
            let c = coeffs[i]
            let out = c.b0 * y + z1[i]
            z1[i] = c.b1 * y - c.a1 * out + z2[i]
            z2[i] = c.b2 * y - c.a2 * out
            y = out
        }
        // Soft limiter to prevent digital clipping on heavy EQ boosts
        let ay = abs(y)
        if ay > 0.96 {
            let sign: Float = y >= 0 ? 1 : -1
            let excess = ay - 0.96
            return sign * (0.96 + 0.04 * Float(tanh(Double(excess * 12.0))))
        }
        return y
    }
}

enum ZSEqualizerDSP {
    static let frequencies: [Double] = [60, 150, 400, 1000, 2400, 15000]
    static let labels: [String] = ["60", "150", "400", "1k", "2.4k", "15k"]

    static func lowShelf(freq: Double, gainDb: Double, sampleRate: Double) -> BiquadCoeffs {
        guard abs(gainDb) >= 0.05, sampleRate > 0 else { return .identity }
        let A = pow(10.0, gainDb / 40.0)
        let w0 = 2.0 * Double.pi * min(freq, sampleRate * 0.45) / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / 2.0 * sqrt((A + 1.0 / A) * (1.0 / 0.9 - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrt(A) * alpha

        let b0 = A * ((A + 1.0) - (A - 1.0) * cosW0 + twoSqrtAAlpha)
        let b1 = 2.0 * A * ((A - 1.0) - (A + 1.0) * cosW0)
        let b2 = A * ((A + 1.0) - (A - 1.0) * cosW0 - twoSqrtAAlpha)
        let a0 = (A + 1.0) + (A - 1.0) * cosW0 + twoSqrtAAlpha
        let a1 = -2.0 * ((A - 1.0) + (A + 1.0) * cosW0)
        let a2 = (A + 1.0) + (A - 1.0) * cosW0 - twoSqrtAAlpha

        return BiquadCoeffs(
            b0: Float(b0 / a0),
            b1: Float(b1 / a0),
            b2: Float(b2 / a0),
            a1: Float(a1 / a0),
            a2: Float(a2 / a0)
        )
    }

    static func peaking(freq: Double, q: Double, gainDb: Double, sampleRate: Double) -> BiquadCoeffs {
        guard abs(gainDb) >= 0.05, sampleRate > 0 else { return .identity }
        let A = pow(10.0, gainDb / 40.0)
        let w0 = 2.0 * Double.pi * min(freq, sampleRate * 0.45) / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * max(0.1, q))

        let b0 = 1.0 + alpha * A
        let b1 = -2.0 * cosW0
        let b2 = 1.0 - alpha * A
        let a0 = 1.0 + alpha / A
        let a1 = -2.0 * cosW0
        let a2 = 1.0 - alpha / A

        return BiquadCoeffs(
            b0: Float(b0 / a0),
            b1: Float(b1 / a0),
            b2: Float(b2 / a0),
            a1: Float(a1 / a0),
            a2: Float(a2 / a0)
        )
    }

    static func highShelf(freq: Double, gainDb: Double, sampleRate: Double) -> BiquadCoeffs {
        guard abs(gainDb) >= 0.05, sampleRate > 0 else { return .identity }
        let A = pow(10.0, gainDb / 40.0)
        let w0 = 2.0 * Double.pi * min(freq, sampleRate * 0.45) / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / 2.0 * sqrt((A + 1.0 / A) * (1.0 / 0.9 - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrt(A) * alpha

        let b0 = A * ((A + 1.0) + (A - 1.0) * cosW0 + twoSqrtAAlpha)
        let b1 = -2.0 * A * ((A - 1.0) + (A + 1.0) * cosW0)
        let b2 = A * ((A + 1.0) + (A - 1.0) * cosW0 - twoSqrtAAlpha)
        let a0 = (A + 1.0) - (A - 1.0) * cosW0 + twoSqrtAAlpha
        let a1 = 2.0 * ((A - 1.0) - (A + 1.0) * cosW0)
        let a2 = (A + 1.0) - (A - 1.0) * cosW0 - twoSqrtAAlpha

        return BiquadCoeffs(
            b0: Float(b0 / a0),
            b1: Float(b1 / a0),
            b2: Float(b2 / a0),
            a1: Float(a1 / a0),
            a2: Float(a2 / a0)
        )
    }

    static func computeAll(bandsDb: [Double], bassBoostDb: Double, sampleRate: Double) -> [BiquadCoeffs] {
        func band(_ i: Int) -> Double { i < bandsDb.count ? bandsDb[i] : 0.0 }
        func clampDb(_ v: Double) -> Double { min(15.0, max(-15.0, v)) }

        return [
            lowShelf(freq: frequencies[0], gainDb: clampDb(band(0) + bassBoostDb), sampleRate: sampleRate),
            peaking(freq: frequencies[1], q: 1.0, gainDb: clampDb(band(1)), sampleRate: sampleRate),
            peaking(freq: frequencies[2], q: 1.0, gainDb: clampDb(band(2)), sampleRate: sampleRate),
            peaking(freq: frequencies[3], q: 1.0, gainDb: clampDb(band(3)), sampleRate: sampleRate),
            peaking(freq: frequencies[4], q: 1.0, gainDb: clampDb(band(4)), sampleRate: sampleRate),
            highShelf(freq: frequencies[5], gainDb: clampDb(band(5)), sampleRate: sampleRate),
        ]
    }

    static func preampGain(bandsDb: [Double], bassBoostDb: Double) -> Float {
        let lowGain = (bandsDb.first ?? 0.0) + bassBoostDb
        let maxBoost = max(0.0, max(lowGain, bandsDb.max() ?? 0.0))
        return Float(max(0.45, pow(10.0, -maxBoost * 0.42 / 20.0)))
    }

    static func equalPowerCrossfade(progress t: Double) -> (outGain: Float, inGain: Float) {
        let c = min(1.0, max(0.0, t))
        return (Float(cos(c * .pi / 2.0)), Float(sin(c * .pi / 2.0)))
    }

    static func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>?,
        frameCount: Int,
        coeffs: [BiquadCoeffs],
        preamp: Float,
        eqEnabled: Bool,
        mono: Bool,
        stateL: inout BiquadChannelState,
        stateR: inout BiquadChannelState
    ) {
        guard frameCount > 0 else { return }
        for i in 0..<frameCount {
            var l = left[i]
            var r = right?[i] ?? l
            if mono && right != nil {
                let m = 0.5 * (l + r)
                l = m
                r = m
            }
            if eqEnabled {
                l = stateL.process(l * preamp, coeffs: coeffs)
                if right != nil {
                    r = stateR.process(r * preamp, coeffs: coeffs)
                }
            }
            left[i] = l
            if let right { right[i] = r }
        }
    }
}
