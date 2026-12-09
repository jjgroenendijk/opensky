// The CRC-32 the game uses for names: reflected polynomial 0xEDB88320, start value 0,
// and no final XOR, unlike zlib's CRC-32.

nonisolated enum GameCRC32 {
    static func update(_ register: UInt32, byte: UInt8) -> UInt32 {
        table[Int((register ^ UInt32(byte)) & 0xFF)] ^ (register >> 8)
    }

    private static let table: [UInt32] = (0 ..< 256).map { index in
        var value = UInt32(index)
        for _ in 0 ..< 8 {
            value = value & 1 == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1
        }
        return value
    }
}
