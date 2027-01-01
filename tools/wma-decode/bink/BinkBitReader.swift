// Least-significant-bit-first reader for Bink packets. A read past the end gives zero
// bits; the caller checks `isOverrun`.

struct BinkBitReader {
    private let bytes: [UInt8]
    let bitCount: Int
    private(set) var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
        bitCount = bytes.count * 8
    }

    var isOverrun: Bool { position > bitCount }
    var bitsLeft: Int { bitCount - position }

    @inline(__always)
    func peek32() -> UInt32 {
        let first = position >> 3
        var window: UInt64 = 0
        if first + 5 <= bytes.count {
            window = UInt64(bytes[first]) | UInt64(bytes[first + 1]) << 8
                | UInt64(bytes[first + 2]) << 16 | UInt64(bytes[first + 3]) << 24
                | UInt64(bytes[first + 4]) << 32
        } else {
            for index in 0 ..< 5 where first + index < bytes.count {
                window |= UInt64(bytes[first + index]) << UInt64(8 * index)
            }
        }
        return UInt32(truncatingIfNeeded: window >> UInt64(position & 7))
    }

    @inline(__always)
    mutating func skip(_ count: Int) { position += count }

    /// Reads 0 to 32 bits.
    @inline(__always)
    mutating func read(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        let value = count == 32 ? peek32() : peek32() & (1 << UInt32(count) - 1)
        position += count
        return Int(value)
    }

    @inline(__always)
    mutating func readFlag() -> Bool { read(1) != 0 }

    mutating func align32() { position = (position + 31) & ~31 }
}
