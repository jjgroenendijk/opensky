// Least-significant-bit-first reader for Bink packets. A read past the end gives zero
// bits and moves `position` on, as the format's own decoders do.

nonisolated struct BinkBitReader {
    private let bytes: [UInt8]
    private(set) var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    var bitsLeft: Int {
        bytes.count * 8 - position
    }

    /// The next 32 bits; the first bit to read is bit 0.
    @inline(__always)
    func peek32() -> UInt32 {
        let first = position >> 3
        var window: UInt64 = 0
        if first + 5 <= bytes.count {
            window = UInt64(bytes[first]) | UInt64(bytes[first + 1]) << 8
                | UInt64(bytes[first + 2]) << 16 | UInt64(bytes[first + 3]) << 24
                | UInt64(bytes[first + 4]) << 32
        } else if first < bytes.count {
            for index in first ..< bytes.count {
                window |= UInt64(bytes[index]) << UInt64(8 * (index - first))
            }
        }
        return UInt32(truncatingIfNeeded: window >> UInt64(position & 7))
    }

    @inline(__always)
    mutating func skip(_ count: Int) {
        position += count
    }

    /// Reads 0 to 31 bits as an unsigned number.
    @inline(__always)
    mutating func read(_ count: Int) -> Int {
        let value = peek32() & (1 << UInt32(count) - 1)
        position += count
        return Int(value)
    }

    @inline(__always)
    mutating func readFlag() -> Bool {
        read(1) != 0
    }

    /// A size, then a sign bit when the size is not 0.
    @inline(__always)
    mutating func readSigned(_ count: Int) -> Int {
        let size = read(count)
        return size != 0 && readFlag() ? -size : size
    }

    /// Moves to the next multiple of 32 bits from the start of the packet.
    mutating func alignToWord() {
        position = (position + 31) & ~31
    }

    /// Throws when fewer than `count` bits are left for `part`.
    func require(_ count: Int, for part: @autoclosure () -> String) throws {
        guard bitsLeft >= count else {
            throw BinkMovieError.malformed("packet ends in the \(part())")
        }
    }
}
