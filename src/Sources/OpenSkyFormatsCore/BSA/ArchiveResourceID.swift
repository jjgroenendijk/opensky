// The 12-byte ID the game gives every archive file, and that model texture lists
// (`MODT`) name: file stem hash, packed extension, folder hash.
// Layout and example: docs/skyrim/formats/bsa.md#resource-ids.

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
        let folderBytes = slash.map { Array(bytes[..<$0]) } ?? []
        let name = slash.map { Array(bytes[($0 + 1)...]) } ?? bytes
        self.init(folderHash: Self.hashFolder(folderBytes), foldedName: name)
    }

    /// The ID of `name` in a folder whose `folderHash(_:)` is known, so a whole
    /// archive hashes each folder once.
    public init(folderHash: UInt32, name: String) {
        self.init(
            folderHash: folderHash, foldedName: Array(name.utf8.prefix { $0 != 0 }.map(Self.fold))
        )
    }

    /// The folder part of the ID, for a folder path without the file name.
    public static func folderHash(_ folder: String) -> UInt32 {
        hashFolder(Array(folder.utf8.prefix { $0 != 0 }.map(fold)))
    }

    private init(folderHash: UInt32, foldedName name: [UInt8]) {
        folder = folderHash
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

    private static func hashFolder(_ folded: [UInt8]) -> UInt32 {
        var bytes = folded
        if bytes.count > 1, bytes.last == UInt8(ascii: "\\") {
            bytes.removeLast()
        }
        return hash(bytes)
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
