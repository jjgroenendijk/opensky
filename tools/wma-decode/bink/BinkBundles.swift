// The nine value lists ("bundles") of a Bink plane, and the trees that code them.

struct BinkTree {
    /// For each static code and each 7-bit window: leaf * 8 + code length.
    private static let lookup: [UInt8] = {
        var table = [UInt8](repeating: 0, count: 16 * 128)
        for code in 0 ..< 16 {
            for leaf in 0 ..< 16 {
                let length = BinkTables.codeLengths[code * 16 + leaf]
                let bits = BinkTables.codeBits[code * 16 + leaf]
                for window in stride(from: bits, to: 128, by: 1 << length) {
                    table[code * 128 + window] = UInt8(leaf * 8 + length)
                }
            }
        }
        return table
    }()

    private var code = 0
    private var symbols = Array(0 ..< 16)

    init() {}

    init(_ reader: inout BinkBitReader) throws {
        guard reader.bitsLeft >= 4 else { throw ToolError(description: "tree ends early") }
        code = reader.read(4)
        guard code != 0 else { return }
        if reader.readFlag() {
            var listed = (0 ... reader.read(3)).map { _ in reader.read(4) }
            listed += (0 ..< 16).filter { !listed.contains($0) }
            symbols = Array(listed.prefix(16))
            return
        }
        for pass in 0 ... reader.read(2) {
            let size = 1 << pass
            var merged: [Int] = []
            for start in stride(from: 0, to: 16, by: 2 * size) {
                var left = symbols[start ..< start + size]
                var right = symbols[start + size ..< start + 2 * size]
                while !left.isEmpty, !right.isEmpty {
                    merged.append(reader.readFlag() ? right.removeFirst() : left.removeFirst())
                }
                merged += left + right
            }
            symbols = merged
        }
    }

    @inline(__always)
    func read(_ reader: inout BinkBitReader) -> Int {
        let entry = Int(Self.lookup[code * 128 + Int(reader.peek32() & 127)])
        reader.skip(entry & 7)
        return symbols[entry >> 3]
    }
}

enum BinkBundleKind: Int, CaseIterable {
    case blockTypes, subBlockTypes, colours, patterns, motionX, motionY, intraDC, interDC, runs
}

struct BinkBundle {
    let kind: BinkBundleKind
    let countWidth: Int
    private var tree = BinkTree()
    private var highTrees: [BinkTree] = []
    private var lastHigh = 0
    private let hasSignedColours: Bool
    private var values: [Int] = []
    private var next = 0
    private var isOpen = true

    init(
        kind: BinkBundleKind, blocksAcross: Int, alignedWidth: Int, hasSignedColours: Bool,
        reader: inout BinkBitReader
    ) throws {
        self.kind = kind
        self.hasSignedColours = hasSignedColours
        let most = switch kind {
        case .subBlockTypes: alignedWidth / 16
        case .colours: blocksAcross * 64
        case .patterns: blocksAcross * 8
        case .runs: blocksAcross * 48
        default: alignedWidth / 8
        }
        countWidth = Int.bitWidth - (most + 511).leadingZeroBitCount
        if kind == .colours { highTrees = try (0 ..< 16).map { _ in try BinkTree(&reader) } }
        if kind != .intraDC, kind != .interDC { tree = try BinkTree(&reader) }
    }

    @inline(__always)
    mutating func take() throws -> Int {
        guard next < values.count else { throw ToolError(description: "\(kind) list is empty") }
        defer { next += 1 }
        return values[next]
    }

    mutating func refill(_ reader: inout BinkBitReader) throws {
        guard isOpen, next >= values.count else { return }
        values.removeAll(keepingCapacity: true)
        next = 0
        let count = reader.read(countWidth)
        guard count > 0 else {
            isOpen = false
            return
        }
        switch kind {
        case .intraDC, .interDC:
            try readDC(count, &reader)
        case .patterns:
            for _ in 0 ..< count {
                guard reader.bitsLeft >= 2 else { throw ToolError(description: "pattern") }
                let low = tree.read(&reader)
                values.append(low | tree.read(&reader) << 4)
            }
        default:
            guard reader.bitsLeft >= 1 else { throw ToolError(description: "\(kind) ends early") }
            if reader.readFlag() {
                let value = readSingle(&reader)
                values.append(contentsOf: repeatElement(value, count: count))
            } else {
                try readCoded(count, &reader)
            }
        }
    }

    private mutating func readSingle(_ reader: inout BinkBitReader) -> Int {
        switch kind {
        case .colours:
            return readColour(&reader)
        case .motionX, .motionY:
            let size = reader.read(4)
            return size != 0 && reader.readFlag() ? -size : size
        default:
            return reader.read(4)
        }
    }

    private mutating func readCoded(_ count: Int, _ reader: inout BinkBitReader) throws {
        var last = 0
        while values.count < count {
            switch kind {
            case .colours:
                guard reader.bitsLeft >= 2 else { throw ToolError(description: "colour") }
                values.append(readColour(&reader))
            case .motionX, .motionY:
                let size = tree.read(&reader)
                values.append(size != 0 && reader.readFlag() ? -size : size)
            case .blockTypes, .subBlockTypes:
                let symbol = tree.read(&reader)
                if symbol < 12 {
                    last = symbol
                    values.append(symbol)
                } else {
                    let repeats = [4, 8, 12, 32][symbol - 12]
                    guard values.count + repeats <= count else {
                        throw ToolError(description: "block type run is too long")
                    }
                    values.append(contentsOf: repeatElement(last, count: repeats))
                }
            default:
                values.append(tree.read(&reader))
            }
        }
    }

    private mutating func readColour(_ reader: inout BinkBitReader) -> Int {
        lastHigh = highTrees[lastHigh].read(&reader)
        let value = lastHigh << 4 | tree.read(&reader)
        guard hasSignedColours else { return value }
        return value & 128 != 0 ? 128 - value & 127 : 128 + value
    }

    private mutating func readDC(_ count: Int, _ reader: inout BinkBitReader) throws {
        func signed(_ width: Int) -> Int {
            let size = reader.read(width)
            return size != 0 && reader.readFlag() ? -size : size
        }
        guard reader.bitsLeft >= 11 else { throw ToolError(description: "DC ends early") }
        var value = kind == .intraDC ? reader.read(11) : signed(10)
        values.append(value)
        while values.count < count {
            let width = reader.read(4)
            for _ in 0 ..< min(8, count - values.count) {
                if width > 0 { value += signed(width) }
                guard (-32768 ... 32767).contains(value) else {
                    throw ToolError(description: "DC out of range")
                }
                values.append(value)
            }
        }
    }
}
