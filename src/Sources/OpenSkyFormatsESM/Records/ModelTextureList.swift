// MODT (and MO2T to MO5T, DMDT): the textures and addon nodes the game loads with a
// model before it reads the mesh. Layout: docs/formats/records.md#model-texture-hashes.

public import Foundation
public import OpenSkyFormatsCore

nonisolated public struct ModelTextureList: Equatable, Sendable {
    /// Below this form version the game ignores the list.
    public static let firstFormVersion: UInt16 = 38
    /// From this form version on, the list starts with a count header.
    public static let headerFormVersion: UInt16 = 40
    static let maximumTextures = Int(UInt16.max)
    static let maximumAddons = Int(UInt8.max)

    public private(set) var textures: [ArchiveResourceID] = []
    /// `ADDN` `DATA` indexes.
    public private(set) var addonIndexes: [UInt32] = []

    public init() {}

    public init(data: Data, formVersion: UInt16) throws {
        guard formVersion >= Self.firstFormVersion else { return }
        var reader = BinaryReader(data)
        var textureCount = reader.bytesRemaining / 12
        var addonCount = 0
        if formVersion >= Self.headerFormVersion {
            let headerCount = try Int(reader.readUInt32())
            textureCount = headerCount >= 1 ? try Int(reader.readUInt32()) : 0
            addonCount = headerCount >= 2 ? try Int(reader.readUInt32()) : 0
            reader.seek(to: 4 * (headerCount + 1))
        }
        for _ in 0 ..< textureCount {
            try textures.append(ArchiveResourceID(
                file: reader.readUInt32(),
                fileExtension: reader.readUInt32(),
                folder: reader.readUInt32()
            ))
        }
        for _ in 0 ..< addonCount {
            try addonIndexes.append(reader.readUInt32())
        }
        clamp()
    }

    /// A second MODT for the same model adds to both lists.
    public mutating func append(_ other: Self) {
        textures += other.textures
        addonIndexes += other.addonIndexes
        clamp()
    }

    private mutating func clamp() {
        textures = Array(textures.prefix(Self.maximumTextures))
        addonIndexes = Array(addonIndexes.prefix(Self.maximumAddons))
    }
}
