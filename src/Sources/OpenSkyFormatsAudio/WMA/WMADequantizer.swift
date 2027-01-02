// Turns the coefficients of a channel into a spectrum: it applies the exponent curve and
// the gain, and fills the holes with noise. Rules: docs/skyrim/formats/wma.md.

import Foundation

/// The fixed noise sequence every WMA decoder makes. All channels share one position.
nonisolated struct WMANoise {
    static let scale: Float = 0.02
    private static let count = 8192
    private static let values: [Float] = {
        var seed: UInt32 = 1
        let factor = 1 / Double(1 << 31) * 3.0.squareRoot() * Double(scale)
        return (0 ..< count).map { _ in
            seed = seed &* 314_159 &+ 1
            return Float(Double(Int32(bitPattern: seed)) * factor)
        }
    }()

    private var position = 0

    @inline(__always)
    mutating func next() -> Float {
        defer { position = (position + 1) & (Self.count - 1) }
        return Self.values[position]
    }
}

nonisolated extension WMAChannel {
    mutating func dequantize(block: WMABlockLayout, totalGain: Int, noise: inout WMANoise?) {
        let shift = curveShift ?? 0
        let gain = Float(pow(10, Double(totalGain) / 20)) / curveMaximum * block.outputScale
        if var active = noise {
            fillWithNoise(block: block, gain: gain, noise: &active)
            noise = active
            return
        }
        for index in 0 ..< block.coefficientEnd {
            let factor = curve[block.curveIndex(index, curveShift: shift)] * gain
            spectrum[index] = coefficients[index] * factor
        }
        for index in block.coefficientEnd ..< block.length {
            spectrum[index] = 0
        }
    }

    private mutating func fillWithNoise(
        block: WMABlockLayout, gain: Float, noise: inout WMANoise
    ) {
        let shift = curveShift ?? 0
        let bandScales = noiseScales(block: block)
        // The curve position starts again at each region and is rounded there.
        var base = 0
        var position = 0
        var source = 0
        for (width, scale) in zip([block.highStart] + block.highBands, [nil] + bandScales) {
            for index in 0 ..< width {
                let value = curve[base + block.curveIndex(index, curveShift: shift)]
                if let scale {
                    spectrum[position] = noise.next() * value * scale
                } else {
                    spectrum[position] = (coefficients[source] + noise.next()) * value * gain
                    source += 1
                }
                position += 1
            }
            base += block.curveIndex(width, curveShift: shift)
        }
        let tail = curve[max(0, base + block.curveIndex(-1, curveShift: shift))] * gain
        for index in position ..< block.length {
            spectrum[index] = noise.next() * tail
        }
    }

    /// The factor for each high band that noise fills, nil for a coded band.
    private func noiseScales(block: WMABlockLayout) -> [Float?] {
        let shift = curveShift ?? 0
        var base = block.curveIndex(block.highStart, curveShift: shift)
        var powers: [Float] = []
        var lastPower: Float = 1
        for (width, gain) in zip(block.highBands, noiseGains) {
            var sum: Float = 0
            for index in 0 ..< width {
                let value = curve[base + block.curveIndex(index, curveShift: shift)]
                sum += value * value
            }
            powers.append(sum / Float(width))
            if gain != nil { lastPower = sum / Float(width) }
            base += block.curveIndex(width, curveShift: shift)
        }
        let common = 1 / (curveMaximum * WMANoise.scale) * block.outputScale
        return zip(powers, noiseGains).map { power, gain in
            gain.map { (power / lastPower).squareRoot() * Float(pow(10, Double($0) / 20)) * common }
        }
    }
}
