// The nine value lists ("bundles") of a Bink plane. The stream sends each list in batches,
// and the blocks take the values one by one.
// See docs/skyrim/formats/bink-codec.md#2-value-bundles.

nonisolated enum BinkBundleKind: Int, CaseIterable {
    case blockTypes, subBlockTypes, colours, patterns, motionX, motionY, intraDC, interDC, runs
}

nonisolated struct BinkBundle {
    /// Added to every count before its width is taken.
    private static let countMargin = 511
    /// Revision k hides the count of a block type batch behind this number.
    private static let hiddenCountMask = 187

    private let kind: BinkBundleKind
    private let revision: BinkRevision
    private let countWidth: Int
    private var tree = BinkTree()
    /// A colour's high nibble uses the tree named by the high nibble before it.
    private var highTrees: [BinkTree] = []
    private var lastHigh = 0
    private var values: [Int] = []
    private var next = 0
    private var isOpen = true

    init(
        kind: BinkBundleKind, size: BinkPlaneSize, revision: BinkRevision,
        reader: inout BinkBitReader
    ) throws {
        self.kind = kind
        self.revision = revision
        let most = switch kind {
        case .blockTypes, .motionX, .motionY, .intraDC, .interDC: size.countedWidth / 8
        case .subBlockTypes: size.countedWidth / 16
        case .colours: size.blocksAcross * 64
        case .patterns: size.blocksAcross * 8
        case .runs: size.blocksAcross * 48
        }
        countWidth = Int.bitWidth - (most + Self.countMargin).leadingZeroBitCount
        if kind == .colours {
            highTrees = try (0 ..< 16).map { _ in try BinkTree(&reader) }
        }
        if kind != .intraDC, kind != .interDC {
            tree = try BinkTree(&reader)
        }
    }

    @inline(__always)
    mutating func take() throws -> Int {
        guard next < values.count else {
            throw BinkMovieError.malformed("no value left in the \(kind) list")
        }
        defer { next += 1 }
        return values[next]
    }

    /// Reads the next batch when the last one is used up. A count of 0 ends the list for the
    /// rest of the plane.
    mutating func refill(_ reader: inout BinkBitReader) throws {
        guard isOpen, next >= values.count else { return }
        values.removeAll(keepingCapacity: true)
        next = 0
        var count = reader.read(countWidth)
        if count > 0, revision == .letterK, kind == .blockTypes || kind == .subBlockTypes {
            count ^= Self.hiddenCountMask
        }
        guard count > 0 else {
            isOpen = false
            return
        }
        switch kind {
        case .intraDC, .interDC:
            try readDC(count, &reader)
        case .patterns:
            try readPatterns(count, &reader)
        case .blockTypes, .subBlockTypes, .colours, .motionX, .motionY, .runs:
            try reader.require(1, for: "\(kind) list")
            if reader.readFlag() {
                let value = readShared(&reader)
                values.append(contentsOf: repeatElement(value, count: count))
            } else {
                try readCoded(count, &reader)
            }
        }
    }

    /// The one value of a batch that holds the same value throughout.
    private mutating func readShared(_ reader: inout BinkBitReader) -> Int {
        switch kind {
        case .colours: readColour(&reader)
        case .motionX, .motionY: reader.readSigned(4)
        case .blockTypes, .subBlockTypes, .patterns, .intraDC, .interDC, .runs: reader.read(4)
        }
    }

    private mutating func readCoded(_ count: Int, _ reader: inout BinkBitReader) throws {
        switch kind {
        case .blockTypes, .subBlockTypes:
            try readTypes(count, &reader)
        case .colours:
            for _ in 0 ..< count {
                try reader.require(2, for: "colour list")
                values.append(readColour(&reader))
            }
        case .motionX, .motionY:
            for _ in 0 ..< count {
                let size = tree.read(&reader)
                values.append(size != 0 && reader.readFlag() ? -size : size)
            }
        case .patterns, .intraDC, .interDC, .runs:
            for _ in 0 ..< count {
                values.append(tree.read(&reader))
            }
        }
    }

    /// Symbols 0 to 11 are types, and the others repeat the last type.
    private mutating func readTypes(_ count: Int, _ reader: inout BinkBitReader) throws {
        var last = 0
        while values.count < count {
            let symbol = tree.read(&reader)
            guard symbol >= 12 else {
                last = symbol
                values.append(symbol)
                continue
            }
            let repeats = BinkTables.typeRepeats[symbol - 12]
            guard values.count + repeats <= count else {
                throw BinkMovieError.malformed("block type run passes the end of its list")
            }
            values.append(contentsOf: repeatElement(last, count: repeats))
        }
    }

    private mutating func readColour(_ reader: inout BinkBitReader) -> Int {
        lastHigh = highTrees[lastHigh].read(&reader)
        let value = lastHigh << 4 | tree.read(&reader)
        guard revision.hasSignedColours else { return value }
        let size = value & 0x7F
        return value & 0x80 != 0 ? 128 - size : 128 + size
    }

    /// One byte for each line of a pattern block, the low nibble first.
    private mutating func readPatterns(_ count: Int, _ reader: inout BinkBitReader) throws {
        for _ in 0 ..< count {
            try reader.require(2, for: "pattern list")
            let low = tree.read(&reader)
            values.append(low | tree.read(&reader) << 4)
        }
    }

    /// The first value is whole, and groups of eight differences follow.
    private mutating func readDC(_ count: Int, _ reader: inout BinkBitReader) throws {
        let width = kind == .intraDC ? 11 : 10
        try reader.require(width, for: "\(kind) list")
        var value = kind == .intraDC ? reader.read(width) : reader.readSigned(width)
        values.append(value)
        while values.count < count {
            let width = reader.read(4)
            for _ in 0 ..< min(8, count - values.count) {
                if width > 0 {
                    value += reader.readSigned(width)
                }
                guard Int16(exactly: value) != nil else {
                    throw BinkMovieError.malformed("\(kind) value \(value)")
                }
                values.append(value)
            }
        }
    }
}
