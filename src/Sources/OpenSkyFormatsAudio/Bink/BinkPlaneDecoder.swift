// Decodes one plane of a Bink picture, block by block.
// See docs/skyrim/formats/bink-codec.md#3-blocks.

nonisolated struct BinkPlaneDecoder {
    private enum BlockType: Int {
        case skip, scaled, motion, run, residue, intra, fill, inter, pattern, raw
    }

    private let revision: BinkRevision
    private let reference: BinkPlane
    private var plane: BinkPlane
    private var bundles: [BinkBundle] = []
    private var numbers = BinkBlockNumbers()
    private var block = [UInt8](repeating: 0, count: 64)

    /// The picture starts as a copy of the last one, so a skipped block needs no work.
    init(reference: BinkPlane, revision: BinkRevision) {
        self.revision = revision
        self.reference = reference
        plane = reference
    }

    mutating func decode(_ reader: inout BinkBitReader) throws -> BinkPlane {
        defer { reader.alignToWord() }
        if revision == .letterK, reader.readFlag() {
            plane.fill(with: UInt8(reader.read(8)))
            return plane
        }
        bundles = try BinkBundleKind.allCases.map {
            try BinkBundle(kind: $0, size: plane.size, revision: revision, reader: &reader)
        }
        for row in 0 ..< plane.size.blocksDown {
            for index in bundles.indices {
                try bundles[index].refill(&reader)
            }
            var column = 0
            while column < plane.size.blocksAcross {
                column += try decodeBlock(column: column, row: row, &reader)
            }
        }
        return plane
    }

    private mutating func take(_ kind: BinkBundleKind) throws -> Int {
        try bundles[kind.rawValue].take()
    }

    private mutating func takeColour() throws -> UInt8 {
        try UInt8(truncatingIfNeeded: take(.colours))
    }

    private mutating func takeType(_ kind: BinkBundleKind) throws -> BlockType {
        let value = try take(kind)
        guard let type = BlockType(rawValue: value) else {
            throw BinkMovieError.malformed("block type \(value)")
        }
        return type
    }

    /// Returns how many columns the block covers.
    private mutating func decodeBlock(
        column: Int, row: Int, _ reader: inout BinkBitReader
    ) throws -> Int {
        let type = try takeType(.blockTypes)
        switch type {
        case .skip:
            break
        case .scaled:
            // The lower half of a 16 x 16 block has this type again, and draws nothing.
            if (row | column) & 1 == 0 {
                try decodeStill(takeType(.subBlockTypes), &reader)
                plane.draw(block, column: column, row: row, scale: 2)
            }
            return 2
        case .motion, .residue, .inter:
            try plane.copy(
                from: reference, column: column, row: row,
                move: SIMD2(take(.motionX), take(.motionY))
            )
            if type == .residue {
                numbers.readResidue(&reader)
            } else if type == .inter {
                try numbers.readTransform(
                    &reader, first: take(.interDC), quantisers: BinkQuantisers.inter
                )
            }
            if type != .motion {
                plane.add(numbers.values, column: column, row: row)
            }
        case .run, .intra, .fill, .pattern, .raw:
            try decodeStill(type, &reader)
            plane.draw(block, column: column, row: row)
        }
        return 1
    }

    /// Decodes an 8 x 8 block that needs no earlier picture into `block`.
    private mutating func decodeStill(_ type: BlockType, _ reader: inout BinkBitReader) throws {
        switch type {
        case .run:
            try decodeRuns(&reader)
        case .intra:
            try numbers.readTransform(
                &reader, first: take(.intraDC), quantisers: BinkQuantisers.intra
            )
            for index in block.indices {
                block[index] = UInt8(truncatingIfNeeded: numbers.values[index])
            }
        case .fill:
            let colour = try takeColour()
            for index in block.indices {
                block[index] = colour
            }
        case .pattern:
            let colours = try (takeColour(), takeColour())
            for line in 0 ..< 8 {
                let pattern = try take(.patterns)
                for offset in 0 ..< 8 {
                    block[line * 8 + offset] = pattern >> offset & 1 == 0 ? colours.0 : colours.1
                }
            }
        case .raw:
            for index in block.indices {
                block[index] = try takeColour()
            }
        case .skip, .scaled, .motion, .residue, .inter:
            throw BinkMovieError.malformed("block type \(type) inside a scaled block")
        }
    }

    /// Runs of one colour, or of single colours, along one of the fixed paths.
    private mutating func decodeRuns(_ reader: inout BinkBitReader) throws {
        try reader.require(4, for: "run block")
        let path = BinkRunPatterns.rows[reader.read(4)]
        var filled = 0
        while filled < 63 {
            let length = try take(.runs) + 1
            guard filled + length <= 64 else {
                throw BinkMovieError.malformed("run passes the end of its block")
            }
            let isOneColour = reader.readFlag()
            var colour: UInt8 = 0
            for step in 0 ..< length {
                if step == 0 || !isOneColour {
                    colour = try takeColour()
                }
                block[path[filled + step]] = colour
            }
            filled += length
        }
        if filled == 63 {
            block[path[63]] = try takeColour()
        }
    }
}
