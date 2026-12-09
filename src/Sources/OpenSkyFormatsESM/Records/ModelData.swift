// A model group: MODL path, MODT texture hashes, and MODS alternate textures.
// Other model slots use the same layout under other tags (MOD2/MO2T/MO2S, ...).
// Layout and sources: docs/formats/records.md.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct ModelData: Equatable, Sendable {
    /// MODS entry: a texture set that replaces the textures of one shape.
    public struct AlternateTexture: Equatable, Sendable {
        /// The shape's name in the mesh.
        public let shapeName: String
        public let textureSet: FormID
        let shapeIndex: Int32
    }

    /// Relative to `Data/meshes`.
    public let path: String
    /// Every MODT of the model, raw, in file order; `textureList` decodes them.
    public let textureHashFields: [Data]
    /// The form version of the record, which sets the MODT layout.
    public let formVersion: UInt16
    public let alternateTextures: [AlternateTexture]

    public var textureHashes: Data? {
        textureHashFields.first
    }

    /// The textures and addon nodes the game loads with the model; empty when no MODT
    /// parses.
    public var textureList: ModelTextureList {
        textureHashFields.reduce(into: ModelTextureList()) { list, field in
            if
                let decoded =
                attempt({ try ModelTextureList(data: field, formVersion: formVersion) })
            {
                list.append(decoded)
            }
        }
    }

    public init(
        path: String,
        textureHashes: Data? = nil,
        formVersion: UInt16 = ModelTextureList.headerFormVersion,
        alternateTextures: [AlternateTexture] = []
    ) {
        self.init(
            path: path,
            textureHashFields: textureHashes.map { [$0] } ?? [],
            formVersion: formVersion,
            alternateTextures: alternateTextures
        )
    }

    public init(
        path: String,
        textureHashFields: [Data],
        formVersion: UInt16,
        alternateTextures: [AlternateTexture]
    ) {
        self.path = path
        self.textureHashFields = textureHashFields
        self.formVersion = formVersion
        self.alternateTextures = alternateTextures
    }

    /// A uint32 count, then per entry a uint32-length name, a TXST FormID, and an int32 index.
    static func alternateTextures(_ reader: inout BinaryReader) throws -> [AlternateTexture] {
        let count = try Int(reader.readUInt32())
        var entries: [AlternateTexture] = []
        for _ in 0 ..< count {
            let length = try Int(reader.readUInt32())
            let start = reader.offset
            guard let name = try TextDecoding.gameText.decode(reader.read(count: length)) else {
                throw BinaryReaderError.invalidString(offset: start)
            }
            try entries.append(AlternateTexture(
                shapeName: name,
                textureSet: reader.readFormID(),
                shapeIndex: reader.readInt32()
            ))
        }
        return entries
    }
}
