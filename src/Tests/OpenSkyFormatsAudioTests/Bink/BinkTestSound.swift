// Random but valid Bink sound packets for tests, with every group length and band.

import Foundation
@testable import OpenSkyFormatsAudio

struct BinkTestSound {
    private let layout: BinkSoundLayout
    private var noise: CodecTestNoise

    init(track: BinkAudioTrack, seed: UInt64) throws {
        layout = try BinkSoundLayout(track: track)
        noise = CodecTestNoise(seed: seed)
    }

    mutating func packet(blocks: Int = 2) -> Data {
        var writer = BinkBitWriter()
        writer.put(0, 32)
        for _ in 0 ..< blocks {
            if layout.usesDCT { writer.put(0, 2) }
            for _ in 0 ..< layout.codedChannels {
                writeSpectrum(&writer)
            }
            writer.alignToWord()
        }
        return writer.data
    }

    private mutating func writeSpectrum(_ writer: inout BinkBitWriter) {
        for _ in 0 ..< 2 {
            writer.put(noise.number(below: 12), 5)
            writer.put(noise.number(below: 1 << 23), 23)
            writer.put(noise.number(below: 2), 1)
        }
        for _ in 1 ..< layout.bandEdges.count {
            writer.put(noise.number(below: 60), 8)
        }
        var index = 2
        while index < layout.length {
            var groups = 1
            if noise.number(below: 2) == 0 {
                writer.put(0, 1)
            } else {
                let code = noise.number(below: 16)
                writer.put(1, 1)
                writer.put(code, 4)
                groups = BinkTables.soundGroupLengths[code]
            }
            let end = min(index + 8 * groups, layout.length)
            let width = noise.number(below: 6)
            writer.put(width, 4)
            if width > 0 {
                for _ in index ..< end {
                    writer.putSigned(
                        noise.number(below: (1 << (width + 1)) - 1) - ((1 << width) - 1),
                        width
                    )
                }
            }
            index = end
        }
    }
}
