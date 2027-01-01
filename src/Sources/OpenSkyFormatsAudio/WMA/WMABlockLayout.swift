// What the decoder knows about one block size: its bands, window, and transform.
// Rules and sources: docs/skyrim/formats/wma.md.

import Foundation

nonisolated struct WMABlockLayout: Sendable {
    let length: Int
    /// How many times the frame was halved to get this block.
    let shift: Int
    /// The coefficients at and above this one are not coded.
    let coefficientEnd: Int
    let exponentBands: [Int]
    /// The first coefficient that noise can replace.
    let highStart: Int
    /// Widths of the bands from `highStart` to `coefficientEnd`.
    let highBands: [Int]
    /// The rising half of the sine window.
    let window: [Float]
    let transform: WMAInverseTransform
    /// Brings the transform output to -1 ... 1. The format works on 16-bit sample values.
    let outputScale: Float

    init(frameLength: Int, shift: Int, sampleRate: Int, noiseStart: Float) {
        let length = frameLength >> shift
        self.length = length
        self.shift = shift
        coefficientEnd = (frameLength - frameLength * 9 / 100) >> shift
        exponentBands = Self.exponentBands(length: length, sampleRate: sampleRate)
        highStart = Int(Float(2 * length) * noiseStart / Float(sampleRate) + 0.5)
        var bands: [Int] = []
        var position = 0
        for width in exponentBands {
            let clipped = min(position + width, coefficientEnd) - max(position, highStart)
            if clipped > 0 { bands.append(clipped) }
            position += width
        }
        highBands = bands
        window = (0 ..< length).map {
            Float(sin((Double($0) + 0.5) * Double.pi / Double(2 * length)))
        }
        transform = WMAInverseTransform(count: length)
        outputScale = 1 / Float(length / 2) / 32768
    }

    private static func exponentBands(length: Int, sampleRate: Int) -> [Int] {
        let row = length.trailingZeroBitCount - 7
        if let rows = WMABandTables.fixedWidths(sampleRate: sampleRate), row < rows.count {
            return rows[row]
        }
        var widths: [Int] = []
        var last = 0
        for frequency in WMABandTables.criticalFrequencies where last < length {
            let edge = (2 * length * frequency + 2 * sampleRate) / (4 * sampleRate) * 4
            let position = min(edge, length)
            if position > last { widths.append(position - last) }
            last = max(last, position)
        }
        return widths
    }

    /// The entry of a curve made for a block of `curveShift` that fits coefficient `index`.
    @inline(__always)
    func curveIndex(_ index: Int, curveShift: Int) -> Int {
        (index << shift) >> curveShift
    }
}
