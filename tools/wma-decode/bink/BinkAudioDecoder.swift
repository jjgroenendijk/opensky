// Decodes Bink audio of the DCT form, mono or stereo, to interleaved Float samples.

import Accelerate

final class BinkAudioDecoder {
    private let channelCount: Int
    private let length: Int
    private let overlap: Int
    private let root: Float
    private let bandEdges: [Int]
    private let steps: [Float]
    private let transform: vDSP.DCT
    private var previous: [[Float]] = []

    init(track: BinkTrack) throws {
        guard track.usesDCT else { throw ToolError(description: "RDFT audio is not supported") }
        let rate = track.sampleRate
        let length = rate < 22050 ? 512 : rate < 44100 ? 1024 : 2048
        guard rate > 0, let transform = vDSP.DCT(count: length, transformType: .III) else {
            throw ToolError(description: "sample rate \(rate)")
        }
        self.transform = transform
        self.length = length
        channelCount = track.channelCount
        overlap = length / 16
        let root = Float(length).squareRoot() / 32768
        self.root = root
        let half = (rate + 1) / 2
        let limits = BinkTables.criticalFrequencies
        let bands = (limits.firstIndex { half <= $0 } ?? 24) + 1
        bandEdges = [2] + (1 ..< bands).map { limits[$0 - 1] * length / half & ~1 } + [length]
        steps = (0 ..< 96).map { Float(exp(Double($0) * 0.15289164787221953823)) * root }
    }

    func decode(_ packet: [UInt8]) throws -> [Float] {
        guard packet.count >= 4 else { return [] }
        var reader = BinkBitReader(bytes: packet)
        reader.skip(32) // the decoded size, which whole blocks do not need
        var output: [Float] = []
        while reader.bitsLeft > 0 {
            reader.skip(2)
            var channels: [[Float]] = []
            for _ in 0 ..< channelCount {
                var spectrum = try readSpectrum(&reader)
                // vDSP halves the first term, and the format does not.
                spectrum[0] *= 2
                channels.append(vDSP.multiply(2 / Float(length), transform.transform(spectrum)))
            }
            mixOverlap(&channels)
            for index in 0 ..< length - overlap {
                for channel in channels { output.append(channel[index]) }
            }
            reader.align32()
        }
        return output
    }

    private func mixOverlap(_ channels: inout [[Float]]) {
        let total = overlap * channelCount
        for channel in previous.indices {
            for index in 0 ..< overlap {
                let weight = Float(index * channelCount + channel)
                channels[channel][index] = (previous[channel][index] * (Float(total) - weight)
                    + channels[channel][index] * weight) / Float(total)
            }
        }
        previous = channels.map { Array($0[(length - overlap)...]) }
    }

    private func readSpectrum(_ reader: inout BinkBitReader) throws -> [Float] {
        var spectrum = [Float](repeating: 0, count: length)
        guard reader.bitsLeft >= 58 else { throw ToolError(description: "audio ends early") }
        for index in 0 ..< 2 {
            let power = reader.read(5)
            let size = Float(reader.read(23)) * Float(sign: .plus, exponent: power - 23, significand: 1)
            spectrum[index] = (reader.readFlag() ? -size : size) * root
        }
        guard reader.bitsLeft >= 8 * (bandEdges.count - 1) else {
            throw ToolError(description: "audio ends early")
        }
        let bandSteps = (1 ..< bandEdges.count).map { _ in steps[min(reader.read(8), 95)] }
        var band = 0
        var index = 2
        while index < length {
            let blocks = reader.readFlag() ? BinkTables.audioRunLengths[reader.read(4)] : 1
            let end = min(index + 8 * blocks, length)
            let width = reader.read(4)
            guard width > 0 else {
                index = end
                continue
            }
            while index < end {
                while index >= bandEdges[band + 1] { band += 1 }
                let size = reader.read(width)
                if size != 0 {
                    spectrum[index] = Float(reader.readFlag() ? -size : size) * bandSteps[band]
                }
                index += 1
            }
        }
        return spectrum
    }
}
