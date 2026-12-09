// The 12-byte ID the game gives every archive file, and that model texture lists
// (`MODT`) name: file stem hash, packed extension, folder hash.
// Layout and example: docs/formats/bsa.md#resource-ids.

nonisolated public struct ArchiveResourceID: Hashable, Sendable {
    public let file: UInt32
    public let fileExtension: UInt32
    public let folder: UInt32

    public init(file: UInt32, fileExtension: UInt32, folder: UInt32) {
        self.file = file
        self.fileExtension = fileExtension
        self.folder = folder
    }

    /// The ID of an archive path such as `textures\a\b.dds`.
    public init(path: String) {
        let bytes = Array(path.utf8.prefix { $0 != 0 }.map(Self.fold))
        let slash = bytes.lastIndex(of: UInt8(ascii: "\\"))
        var folderBytes = slash.map { Array(bytes[..<$0]) } ?? []
        if folderBytes.count > 1, folderBytes.last == UInt8(ascii: "\\") {
            folderBytes.removeLast()
        }
        let name = slash.map { Array(bytes[($0 + 1)...]) } ?? bytes
        folder = Self.hash(folderBytes)
        guard let dot = name.lastIndex(of: UInt8(ascii: ".")) else {
            file = 0
            fileExtension = 0
            return
        }
        file = Self.hash(name[..<dot])
        fileExtension = name[(dot + 1)...].prefix(4).enumerated().reduce(0) { packed, element in
            packed | UInt32(element.element) << (8 * UInt32(element.offset))
        }
    }

    private static func fold(_ byte: UInt8) -> UInt8 {
        switch byte {
        case UInt8(ascii: "/"): UInt8(ascii: "\\")
        case UInt8(ascii: "A") ... UInt8(ascii: "Z"): byte + 32
        default: byte
        }
    }

    private static func hash(_ bytes: some Sequence<UInt8>) -> UInt32 {
        bytes.reduce(0) { GameCRC32.update($0, byte: $1) }
    }
}
