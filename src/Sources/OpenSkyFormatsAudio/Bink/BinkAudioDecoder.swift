// Bink 1 sound decoder: packets in, interleaved Float PCM out. The track says which of the
// two transforms it uses. See docs/skyrim/formats/bink-audio.md.

import Accelerate
public import Foundation

nonisolated public final class BinkAudioDecoder {
    /// Everything before the coefficients of a block: two numbers of 29 bits.
    private static let wholeNumberBits = 29
    private static let largestStep = 95

    private let layout: BinkSoundLayout
    private let transform: BinkSoundTransform
    /// The end of the last block, for each coded channel; empty before the first block.
    private var previous: [[Float]] = []

    public init(track: BinkAudioTrack) throws {
        layout = try BinkSoundLayout(track: track)
        transform = try BinkSoundTransform(layout: layout)
    }

    /// Interleaved Float PCM at the track's rate and channel count.
    public func decode(packet: Data) throws -> [Float] {
        var reader = BinkBitReader(bytes: [UInt8](packet))
        // The decoded size, which whole blocks do not need.
        try reader.require(32, for: "sound header")
        reader.skip(32)
        var output: [Float] = []
        while reader.bitsLeft > 0 {
            try decodeBlock(&reader, into: &output)
            reader.alignToWord()
        }
        return output
    }

    private func decodeBlock(_ reader: inout BinkBitReader, into output: inout [Float]) throws {
        if layout.usesDCT {
            reader.skip(2)
        }
        var channels = try (0 ..< layout.codedChannels).map { _ in
            try transform.samples(of: readSpectrum(&reader))
        }
        mixOverlap(into: &channels)
        for index in 0 ..< layout.length - layout.overlap {
            for channel in channels {
                output.append(channel[index])
            }
        }
    }

    /// The start of a block fades in over the end of the block before it.
    private func mixOverlap(into channels: inout [[Float]]) {
        let total = Float(layout.overlap * channels.count)
        for (channel, end) in previous.enumerated() {
            for index in 0 ..< layout.overlap {
                let weight = Float(index * channels.count + channel)
                channels[channel][index] =
                    (end[index] * (total - weight) + channels[channel][index] * weight) / total
            }
        }
        previous = channels.map { Array($0.suffix(layout.overlap)) }
    }

    private func readSpectrum(_ reader: inout BinkBitReader) throws -> [Float] {
        var spectrum = [Float](repeating: 0, count: layout.length)
        try reader.require(2 * Self.wholeNumberBits, for: "sound block")
        for index in 0 ..< 2 {
            spectrum[index] = readWholeNumber(&reader) * layout.scale
        }
        let bandCount = layout.bandEdges.count - 1
        try reader.require(8 * bandCount, for: "sound bands")
        let steps = (0 ..< bandCount).map { _ in
            layout.steps[min(reader.read(8), Self.largestStep)]
        }
        var band = 0
        var index = 2
        while index < layout.length {
            let length = reader.readFlag() ? BinkTables.soundGroupLengths[reader.read(4)] : 1
            let end = min(index + 8 * length, layout.length)
            let width = reader.read(4)
            guard width > 0 else {
                index = end
                continue
            }
            while index < end {
                while index >= layout.bandEdges[band + 1] {
                    band += 1
                }
                spectrum[index] = Float(reader.readSigned(width)) * steps[band]
                index += 1
            }
        }
        return spectrum
    }

    /// 5 bits of exponent, 23 bits of size, and a sign.
    private func readWholeNumber(_ reader: inout BinkBitReader) -> Float {
        let exponent = reader.read(5) - 23
        let size = Float(reader.read(23))
        let value = size * Float(sign: .plus, exponent: exponent, significand: 1)
        return reader.readFlag() ? -value : value
    }
}

/// The fixed sizes of a sound track, which follow from its rate and its transform.
nonisolated struct BinkSoundLayout {
    /// The natural logarithm of the ratio between two steps.
    private static let stepGrowth = 0.15289164787221953823

    let usesDCT: Bool
    let length: Int
    let overlap: Int
    /// The DCT form codes each channel alone; the other form codes interleaved samples.
    let codedChannels: Int
    let scale: Float
    let bandEdges: [Int]
    let steps: [Float]

    init(track: BinkAudioTrack) throws {
        guard track.sampleRate > 0, (1 ... 2).contains(track.channelCount) else {
            throw BinkMovieError.malformed(
                "sound of \(track.channelCount) channels at \(track.sampleRate) Hz"
            )
        }
        let base = track.sampleRate < 22050 ? 512 : track.sampleRate < 44100 ? 1024 : 2048
        let interleaved = track.usesDCT ? 1 : track.channelCount
        usesDCT = track.usesDCT
        length = base * interleaved
        overlap = length / 16
        codedChannels = track.usesDCT ? track.channelCount : 1
        let root = Float(length).squareRoot()
        scale = track.usesDCT ? root / 32768 : 2 / (root * 32768)
        bandEdges = Self.bandEdges(
            halfRate: (track.sampleRate * interleaved + 1) / 2,
            length: length
        )
        steps = (0 ... 95).map { [scale] in Float(exp(Double($0) * Self.stepGrowth)) * scale }
    }

    /// Even edges at the critical frequencies of hearing, up to half the sample rate.
    static func bandEdges(halfRate: Int, length: Int) -> [Int] {
        let limits = CriticalBands.upperEdges
        let count = (limits.dropLast().firstIndex { halfRate <= $0 } ?? limits.count - 1) + 1
        return [2] + limits.prefix(count - 1).map { $0 * length / halfRate & ~1 } + [length]
    }
}

/// The inverse transform of either form, one block at a time.
nonisolated struct BinkSoundTransform {
    private enum Form {
        case cosine(vDSP.DCT)
        case fourier(vDSP.DiscreteFourierTransform<Float>)
    }

    private let form: Form
    private let length: Int

    init(layout: BinkSoundLayout) throws {
        length = layout.length
        if layout.usesDCT {
            guard let transform = vDSP.DCT(count: layout.length, transformType: .III) else {
                throw BinkMovieError.unsupported("sound block of \(layout.length) samples")
            }
            form = .cosine(transform)
        } else {
            form = try .fourier(vDSP.DiscreteFourierTransform(
                count: layout.length, direction: .inverse, transformType: .complexReal,
                ofType: Float.self
            ))
        }
    }

    func samples(of spectrum: [Float]) -> [Float] {
        switch form {
        case let .cosine(transform):
            // vDSP halves the first term, and the format does not.
            var spectrum = spectrum
            spectrum[0] *= 2
            return vDSP.multiply(2 / Float(length), transform.transform(spectrum))
        case let .fourier(transform):
            return fourierSamples(of: spectrum, transform)
        }
    }

    /// The spectrum holds the constant term, the term at half the rate, and then pairs of a
    /// cosine and a sine part. vDSP gives the even and the odd samples apart.
    private func fourierSamples(
        of spectrum: [Float], _ transform: vDSP.DiscreteFourierTransform<Float>
    ) -> [Float] {
        let pairs = length / 2
        var real = (0 ..< pairs).map { spectrum[2 * $0] / 2 }
        var imaginary = (0 ..< pairs).map { -spectrum[2 * $0 + 1] / 2 }
        real[0] = spectrum[0] / 2
        imaginary[0] = spectrum[1] / 2
        let halves = transform.transform(real: real, imaginary: imaginary)
        var samples = [Float](repeating: 0, count: length)
        for index in 0 ..< pairs {
            samples[2 * index] = halves.real[index]
            samples[2 * index + 1] = halves.imaginary[index]
        }
        return samples
    }
}
