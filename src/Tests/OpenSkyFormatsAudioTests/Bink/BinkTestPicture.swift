// Random but valid Bink pictures for tests. They use every block type, so a change to any
// part of the decoder changes the result.

import Foundation
@testable import OpenSkyFormatsAudio

struct BinkTestPicture {
    private static let alphaFlag: UInt32 = 0x0010_0000

    let movie: BinkMovie
    let revision: BinkRevision
    private var noise: CodecTestNoise

    init(movie: BinkMovie, seed: UInt64) throws {
        self.movie = movie
        guard let revision = BinkRevision(rawValue: movie.revision) else {
            throw BinkMovieError.unsupported("test revision")
        }
        self.revision = revision
        noise = CodecTestNoise(seed: seed)
    }

    /// The first picture must not build on an earlier one.
    mutating func packet(isFirst: Bool) throws -> Data {
        var writer = BinkBitWriter()
        let halves = (movie.videoFlags & Self.alphaFlag != 0 ? [false] : []) + [false, true, true]
        for (index, isHalf) in halves.enumerated() {
            if revision.hasPlaneHeaders, index == 0 || index == halves.count - 3 {
                writer.put(0, 32)
            }
            let size = BinkPlaneSize(
                pictureWidth: movie.width, pictureHeight: movie.height, isHalf: isHalf
            )
            try BinkPlaneWriter(size: size, revision: revision)
                .write(rows(size, isFirst: isFirst), to: &writer)
        }
        return writer.data
    }

    private mutating func rows(_ size: BinkPlaneSize, isFirst: Bool) throws -> [[BinkTestBlock]] {
        var rows: [[BinkTestBlock]] = []
        var scaled: Set<Int> = []
        for row in 0 ..< size.blocksDown {
            var blocks: [BinkTestBlock] = []
            var column = 0
            var above = scaled
            scaled = []
            while column < size.blocksAcross {
                if above.remove(column) != nil {
                    blocks.append(BinkTestBlock(type: 1))
                    column += 2
                    continue
                }
                let hasRoom = row & 1 == 0 && column & 1 == 0 && row + 1 < size.blocksDown
                    && column + 1 < size.blocksAcross
                if hasRoom, noise.number(below: 5) == 0 {
                    try blocks.append(scaledBlock())
                    scaled.insert(column)
                    column += 2
                    continue
                }
                try blocks.append(
                    isFirst || noise.number(below: 2) == 0
                        ? stillBlock([3, 5, 6, 8, 9][noise.number(below: 5)])
                        : movingBlock(column: column, row: row, size: size)
                )
                column += 1
            }
            rows.append(blocks)
        }
        return rows
    }

    private mutating func scaledBlock() throws -> BinkTestBlock {
        let inner = try stillBlock([3, 5, 6, 8, 9][noise.number(below: 5)])
        var block = BinkTestBlock(type: 1, values: inner.values, bits: inner.bits)
        block.values[.subBlockTypes] = [inner.type]
        return block
    }

    private mutating func colours(_ count: Int) -> [Int] {
        (0 ..< count).map { _ in noise.number(below: 256) }
    }

    private mutating func stillBlock(_ type: Int) throws -> BinkTestBlock {
        var block = BinkTestBlock(type: type)
        switch type {
        case 3:
            fillRuns(&block)
        case 5:
            block.values[.intraDC] = [noise.number(below: 2048)]
            block.bits = try numbers { reader, numbers in
                try numbers.readTransform(&reader, first: 0, quantisers: BinkQuantisers.intra)
            }
        case 8:
            block.values[.colours] = colours(2)
            block.values[.patterns] = colours(8)
        default:
            block.values[.colours] = colours(type == 9 ? 64 : 1)
        }
        return block
    }

    private mutating func fillRuns(_ block: inout BinkTestBlock) {
        block.bits = [SIMD2(noise.number(below: 16), 4)]
        var filled = 0
        var lengths: [Int] = []
        var colourCount = 0
        while filled < 63 {
            let length = min(noise.number(below: 16) + 1, 64 - filled)
            let isOneColour = noise.number(below: 2)
            lengths.append(length - 1)
            block.bits.append(SIMD2(isOneColour, 1))
            colourCount += isOneColour == 1 ? 1 : length
            filled += length
        }
        block.values[.runs] = lengths
        block.values[.colours] = colours(colourCount + (filled == 63 ? 1 : 0))
    }

    private mutating func movingBlock(
        column: Int, row: Int, size: BinkPlaneSize
    ) throws -> BinkTestBlock {
        var block = BinkTestBlock(type: [0, 2, 4, 7][noise.number(below: 4)])
        guard block.type != 0 else { return block }
        block.values[.motionX] = [move(from: column, count: size.blocksAcross)]
        block.values[.motionY] = [move(from: row, count: size.blocksDown)]
        if block.type == 4 {
            block.bits = try numbers { $1.readResidue(&$0) }
        } else if block.type == 7 {
            block.values[.interDC] = [noise.number(below: 2047) - 1023]
            block.bits = try numbers { reader, numbers in
                try numbers.readTransform(&reader, first: 0, quantisers: BinkQuantisers.inter)
            }
        }
        return block
    }

    /// A move of up to 15 pixels that stays in the picture.
    private mutating func move(from block: Int, count: Int) -> Int {
        let target = block * 8 + noise.number(below: 31) - 15
        return min(max(target, 0), 8 * (count - 1)) - block * 8
    }

    /// Any bits are valid here. The decoder itself tells how many a block uses.
    private mutating func numbers(
        _ read: (inout BinkBitReader, inout BinkBlockNumbers) throws -> Void
    ) throws -> [SIMD2<Int>] {
        var writer = BinkBitWriter()
        for _ in 0 ..< 256 {
            writer.put(noise.number(below: 65536), 16)
        }
        var reader = BinkBitReader(bytes: writer.bytes)
        let start = reader.bitsLeft
        var block = BinkBlockNumbers()
        try read(&reader, &block)
        let used = start - reader.bitsLeft
        return (0 ..< used).map { SIMD2(Int(writer.bytes[$0 >> 3]) >> ($0 & 7) & 1, 1) }
    }
}
