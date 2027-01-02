// A prefix code (Huffman code) with a two-step lookup: one table for short codes,
// and one small table for each group of longer codes that share a start.

nonisolated struct WMAPrefixCode: Sendable {
    private static let rootBits = 9

    private struct Entry {
        /// A symbol, or the start of a second table when `length` is negative.
        var value: Int32 = 0
        /// Code length in bits. Zero marks a bit pattern that is no code.
        var length: Int32 = 0
    }

    /// A code longer than the root table.
    private struct LongCode {
        let pattern: UInt32
        let length: Int
        let symbol: Int
    }

    private var entries: [Entry]

    /// `lengths` and `symbols` list the codes from the lowest to the highest bit pattern.
    /// The lengths alone then fix every pattern.
    init(lengths: [Int], symbols: [Int]) {
        entries = Array(repeating: Entry(), count: 1 << Self.rootBits)
        var groups: [Int: [LongCode]] = [:]
        var next: UInt64 = 0
        for (length, symbol) in zip(lengths, symbols) {
            let pattern = UInt32(truncatingIfNeeded: next)
            next += 1 << UInt64(32 - length)
            let root = Int(pattern >> UInt32(32 - Self.rootBits))
            if length <= Self.rootBits {
                fill(at: root, count: 1 << (Self.rootBits - length), symbol: symbol, length: length)
            } else {
                groups[root, default: []].append(
                    LongCode(pattern: pattern, length: length, symbol: symbol)
                )
            }
        }
        for (root, codes) in groups.sorted(by: { $0.key < $1.key }) {
            let bits = (codes.map(\.length).max() ?? 0) - Self.rootBits
            let base = entries.count
            entries[root] = Entry(value: Int32(base), length: Int32(-bits))
            entries.append(contentsOf: repeatElement(Entry(), count: 1 << bits))
            for code in codes {
                let index = Int((code.pattern << UInt32(Self.rootBits)) >> UInt32(32 - bits))
                let count = 1 << (bits + Self.rootBits - code.length)
                fill(at: base + index, count: count, symbol: code.symbol, length: code.length)
            }
        }
    }

    private mutating func fill(at start: Int, count: Int, symbol: Int, length: Int) {
        for index in start ..< start + count {
            entries[index] = Entry(value: Int32(symbol), length: Int32(length))
        }
    }

    /// The next symbol, or nil when the bits match no code.
    @inline(__always)
    func decode(_ reader: inout WMABitReader) -> Int? {
        let window = reader.peek32()
        var entry = entries[Int(window >> UInt32(32 - Self.rootBits))]
        if entry.length < 0 {
            let index = (window << UInt32(Self.rootBits)) >> UInt32(32 + entry.length)
            entry = entries[Int(entry.value) + Int(index)]
        }
        guard entry.length > 0 else { return nil }
        reader.skip(Int(entry.length))
        return Int(entry.value)
    }
}
