// LTEX landscape texture: names the TXST that holds the texture paths.
// Layout and sources: docs/skyrim/formats/land.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct LandTexture: Sendable {
    public let formID: FormID
    public let editorID: String?
    /// TNAM — the TXST texture set this landscape texture draws from.
    public let textureSet: FormID?
    /// MNAM: the MATT material of ground painted with this texture. Terrain is
    /// LAND, not a collision mesh, so it names its footstep material here.
    public let materialType: FormID?
    /// Repeated GNAM fields — GRAS records eligible where this LTEX contributes.
    public let grasses: [FormID]
    /// HNAM havok friction and restitution, 0-255 each.
    public let havokFriction: UInt8?
    public let havokRestitution: UInt8?
    /// SNAM — texture specular exponent.
    public let specularExponent: UInt8?
    /// INAM — SSE flag for ground that takes the snow shader.
    public let isSnow: Bool
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        guard record.type == "LTEX" else {
            throw ESMError.malformed("expected LTEX record, got \(record.type)")
        }
        var rest = try RecordFields(record: record, type: "LTEX")
        let recordID = rest.formID
        formID = recordID

        var editorID: String?
        var textureSet: FormID?
        var materialType: FormID?
        var grasses: [FormID] = []
        try rest.readEach { field in
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID":
                editorID = try reader.readZString()
            case "TNAM":
                textureSet = try FormID(reader.readUInt32())
            case "MNAM":
                guard field.data.count == 4 else { break }
                let id = try FormID(reader.readUInt32())
                materialType = id.isNull ? nil : id
            case "GNAM":
                try grasses.append(FormID(reader.readUInt32()))
            default:
                return false
            }
            return true
        }
        let havok = rest
            .read("HNAM") { try (friction: $0.readUInt8(), restitution: $0.readUInt8()) }
        havokFriction = havok?.friction
        havokRestitution = havok?.restitution
        specularExponent = rest.uint8("SNAM")
        isSnow = (rest.uint32("INAM") ?? 0) != 0
        skipped = rest.finish()
        self.editorID = editorID
        self.textureSet = textureSet
        self.materialType = materialType
        self.grasses = grasses
    }
}

nonisolated extension LandTexture {
    /// A LAND layer with a null LTEX draws this LTEX (docs/skyrim/formats/land.md).
    public static let nullFallbackEditorID = "LDirt02"

    /// Keys textures by raw FormID, with the null FormID keyed to the fallback.
    public static func index(_ textures: [LandTexture]) -> [UInt32: LandTexture] {
        var index: [UInt32: LandTexture] = [:]
        for texture in textures {
            index[texture.formID.rawValue] = texture
        }
        let fallback = textures.last {
            $0.editorID?.caseInsensitiveCompare(nullFallbackEditorID) == .orderedSame
        }
        if let fallback {
            index[0] = fallback
        }
        return index
    }
}
