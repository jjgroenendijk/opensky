// The prefix codes of a Bink picture: 16 fixed codes with 16 leaves each. A tree in the
// stream picks a code and says which symbol each leaf stands for.
// See docs/skyrim/formats/bink-codec.md#trees.

nonisolated struct BinkTree: Sendable {
    private static let longestCode = 7
    /// For each code and each 7-bit window: leaf * 8 + code length.
    private static let lookup: [UInt8] = makeLookup()

    private var code = 0
    private var symbols = (0 ..< 16).map { UInt8($0) }

    init() {}

    init(_ reader: inout BinkBitReader) throws {
        try reader.require(4, for: "tree")
        code = reader.read(4)
        guard code != 0 else { return }
        if reader.readFlag() {
            readList(&reader)
        } else {
            readMerges(&reader)
        }
    }

    @inline(__always)
    func read(_ reader: inout BinkBitReader) -> Int {
        let window = Int(reader.peek32() & (1 << UInt32(Self.longestCode) - 1))
        let entry = Int(Self.lookup[code << Self.longestCode | window])
        reader.skip(entry & 7)
        return Int(symbols[entry >> 3])
    }

    /// The first leaves are named, and the rest take the unnamed symbols in rising order.
    private mutating func readList(_ reader: inout BinkBitReader) {
        let count = reader.read(3) + 1
        let named = (0 ..< count).map { _ in UInt8(reader.read(4)) }
        symbols = Array((named + (0 ..< 16).filter { !named.contains($0) }).prefix(16))
        // A damaged list can name a symbol twice; the count still has to be 16.
        symbols += repeatElement(0, count: 16 - symbols.count)
    }

    /// A merge sort whose comparisons are the bits of the stream.
    private mutating func readMerges(_ reader: inout BinkBitReader) {
        for pass in 0 ... reader.read(2) {
            let size = 1 << pass
            var merged: [UInt8] = []
            merged.reserveCapacity(16)
            for start in stride(from: 0, to: 16, by: 2 * size) {
                var left = symbols[start ..< start + size]
                var right = symbols[start + size ..< start + 2 * size]
                while let first = left.first, let second = right.first {
                    if reader.readFlag() {
                        merged.append(second)
                        right.removeFirst()
                    } else {
                        merged.append(first)
                        left.removeFirst()
                    }
                }
                merged += left + right
            }
            symbols = merged
        }
    }

    private static func makeLookup() -> [UInt8] {
        var table = [UInt8](repeating: 0, count: 16 << longestCode)
        for code in 0 ..< 16 {
            let lengths = BinkTables.codeLengths[code]
            for (leaf, bits) in codeBits(code: code, lengths: lengths).enumerated() {
                let length = lengths[leaf]
                for window in stride(from: bits, to: 1 << longestCode, by: 1 << length) {
                    table[code << longestCode | window] = UInt8(leaf << 3 | length)
                }
            }
        }
        return table
    }

    /// The bits of each leaf, the first sent bit in bit 0. The lengths, which never fall from
    /// one leaf to the next, fix them: the codes count up. The first two codes of the format
    /// give the same bits to the leaves of one length in the order of their number.
    static func codeBits(code: Int, lengths: [Int]) -> [Int] {
        var bits: [Int] = []
        var next = 0
        for (leaf, length) in lengths.enumerated() {
            if leaf > 0 {
                next = (next + 1) << (length - lengths[leaf - 1])
            }
            bits.append((0 ..< length).reduce(0) { $0 | (next >> $1 & 1) << (length - 1 - $1) })
        }
        guard code < 2 else { return bits }
        return Set(lengths).sorted().flatMap { length in
            lengths.indices.filter { lengths[$0] == length }.map { bits[$0] }.sorted()
        }
    }
}
