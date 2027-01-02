// The state of one channel: its exponent curve, its coefficients, and the samples
// that the next block still overlaps. Rules and sources: docs/skyrim/formats/wma.md.

import Foundation

nonisolated struct WMAChannel {
    private static let firstExponent = 36
    private static let exponentRange = -60 ... 95
    /// The curve value of each exponent: 10 to the power exponent / 16.
    private static let curveValues = exponentRange.map { Float(pow(10, Double($0) / 16)) }

    /// The value the coefficients of a band are multiplied with.
    private(set) var curve: [Float]
    private(set) var curveMaximum: Float = 1
    /// The block size the curve was made for, or nil before the first curve.
    private(set) var curveShift: Int?

    var isCoded = false
    /// Gain in decibels of each high band that noise fills, nil for a coded band.
    var noiseGains: [Int?] = []
    private(set) var coefficients: [Float]
    var spectrum: [Float]
    private var overlap: [Float]
    private let frameLength: Int

    init(frameLength: Int) {
        self.frameLength = frameLength
        curve = Array(repeating: 1, count: frameLength)
        coefficients = Array(repeating: 0, count: frameLength)
        spectrum = coefficients
        overlap = Array(repeating: 0, count: 2 * frameLength)
    }

    // MARK: Bitstream

    mutating func readCurve(_ reader: inout WMABitReader, block: WMABlockLayout) throws {
        var exponent = Self.firstExponent
        var position = 0
        var maximum: Float = 0
        for width in block.exponentBands {
            guard let symbol = WMACodeTables.exponentSteps.decode(&reader) else {
                throw WMAError.malformedPacket("unknown exponent code")
            }
            exponent += symbol - 60
            guard Self.exponentRange.contains(exponent) else {
                throw WMAError.malformedPacket("exponent \(exponent) out of range")
            }
            let value = Self.curveValues[exponent - Self.exponentRange.lowerBound]
            maximum = max(maximum, value)
            for index in position ..< position + width {
                curve[index] = value
            }
            position += width
        }
        curveMaximum = maximum
        curveShift = block.shift
    }

    /// The bands that noise fills carry no coefficients.
    func codedCount(in block: WMABlockLayout) -> Int {
        zip(noiseGains, block.highBands).reduce(block.coefficientEnd) { count, band in
            band.0 == nil ? count : count - band.1
        }
    }

    mutating func readCoefficients(
        _ reader: inout WMABitReader, block: WMABlockLayout, code: WMACoefficientCode,
        escape: WMAEscapeWidths
    ) throws {
        for index in 0 ..< block.length {
            coefficients[index] = 0
        }
        let count = codedCount(in: block)
        var position = 0
        while position < count {
            guard let symbol = code.code.decode(&reader) else {
                throw WMAError.malformedPacket("unknown coefficient code")
            }
            if symbol == WMACoefficientCode.endSymbol { return }
            let level: Float
            if symbol == WMACoefficientCode.escapeSymbol {
                level = Float(reader.read(escape.level))
                position += reader.read(escape.run)
            } else {
                level = code.levels[symbol]
                position += code.runs[symbol]
            }
            guard position < count else {
                throw WMAError.malformedPacket("coefficient run past the end of the block")
            }
            coefficients[position] = reader.readFlag() ? level : -level
            position += 1
        }
    }

    // MARK: Samples

    /// Transforms the spectrum and adds it to the samples of the blocks before it.
    mutating func addBlock(
        at position: Int, neighbours: WMABlockNeighbours, buffers: inout WMATransformBuffers
    ) {
        let block = neighbours.current
        block.transform.transform(spectrum, &buffers)
        let start = frameLength / 2 + position - block.length / 2
        addRise(buffers.samples, at: start, block: block, previous: neighbours.previous)
        writeFall(buffers.samples, at: start, block: block, next: neighbours.next)
    }

    /// The first half rises over the block before it, in a window as long as the shorter one.
    private mutating func addRise(
        _ samples: [Float], at start: Int, block: WMABlockLayout, previous: WMABlockLayout
    ) {
        let rise = min(block.length, previous.length)
        let gap = (block.length - rise) / 2
        let window = block.length <= rise ? block.window : previous.window
        for index in 0 ..< rise {
            overlap[start + gap + index] += samples[gap + index] * window[index]
        }
        for index in gap + rise ..< block.length {
            overlap[start + index] = samples[index]
        }
    }

    /// The second half falls where the next block will rise.
    private mutating func writeFall(
        _ samples: [Float], at start: Int, block: WMABlockLayout, next: WMABlockLayout
    ) {
        let fall = min(block.length, next.length)
        let gap = (block.length - fall) / 2
        let window = block.length <= fall ? block.window : next.window
        let fallStart = block.length + gap
        for index in block.length ..< fallStart {
            overlap[start + index] = samples[index]
        }
        for index in 0 ..< fall {
            overlap[start + fallStart + index] =
                samples[fallStart + index] * window[fall - 1 - index]
        }
        for index in fallStart + fall ..< 2 * block.length {
            overlap[start + index] = 0
        }
    }

    /// Writes the finished samples of the frame into every `stride`th place of `output`.
    func writeFrame(into output: inout [Float], from start: Int, stride: Int) {
        for index in 0 ..< frameLength {
            output[start + index * stride] = overlap[index]
        }
    }

    mutating func endFrame() {
        for index in 0 ..< frameLength {
            overlap[index] = overlap[index + frameLength]
        }
    }
}

/// Bit widths of an escaped coefficient.
nonisolated struct WMAEscapeWidths {
    let level: Int
    let run: Int

    init(totalGain: Int, frameBits: Int) {
        level = switch totalGain {
        case ..<15: 13
        case ..<32: 12
        case ..<40: 11
        case ..<45: 10
        default: 9
        }
        run = frameBits
    }
}

/// A block with the sizes on both sides, which set the shape of its window.
nonisolated struct WMABlockNeighbours {
    let previous: WMABlockLayout
    let current: WMABlockLayout
    let next: WMABlockLayout
}
