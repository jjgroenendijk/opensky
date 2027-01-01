// Most-significant-bit-first reader for WMA packets. A read past the end gives
// zero bits and moves `position` on, so a caller checks `isOverrun` once per block.

nonisolated struct WMABitReader {
    private let bytes: [UInt8]
    let bitCount: Int
    private(set) var position: Int

    init(bytes: [UInt8], bitCount: Int? = nil, position: Int = 0) {
        self.bytes = bytes
        self.bitCount = min(bitCount ?? bytes.count * 8, bytes.count * 8)
        self.position = position
    }

    var isOverrun: Bool {
        position > bitCount
    }

    var bitsLeft: Int {
        bitCount - position
    }

    /// The next 32 bits, left aligned, without a move of the position.
    @inline(__always)
    func peek32() -> UInt32 {
        let first = position >> 3
        var window: UInt64 = 0
        if first + 5 <= bytes.count {
            window = UInt64(bytes[first]) << 32 | UInt64(bytes[first + 1]) << 24
                | UInt64(bytes[first + 2]) << 16 | UInt64(bytes[first + 3]) << 8
                | UInt64(bytes[first + 4])
        } else {
            for index in first ..< first + 5 {
                window = window << 8 | (index < bytes.count ? UInt64(bytes[index]) : 0)
            }
        }
        return UInt32(truncatingIfNeeded: window >> UInt64(8 - position & 7))
    }

    @inline(__always)
    mutating func skip(_ count: Int) {
        position += count
    }

    /// Reads 0 to 32 bits as an unsigned number.
    @inline(__always)
    mutating func read(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        let value = peek32() >> UInt32(32 - count)
        position += count
        return Int(value)
    }

    @inline(__always)
    mutating func readFlag() -> Bool {
        read(1) != 0
    }
}
