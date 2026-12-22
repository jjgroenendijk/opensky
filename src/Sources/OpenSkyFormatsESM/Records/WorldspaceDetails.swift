// WRLD fields beyond the core `Worldspace` decode: map data and offsets,
// bounds, LOD water, large references, and raw height and offset tables.
// Layout and sources: docs/skyrim/formats/world-records.md.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct WorldspaceMapData: Equatable, Sendable {
    /// The map size in pixels.
    public let usableDimensions: SIMD2<Int32>
    public let northWestCell: SIMD2<Int16>
    public let southEastCell: SIMD2<Int16>
    public let cameraMinHeight: Float?
    public let cameraMaxHeight: Float?
    public let cameraInitialPitch: Float?

    init(_ reader: inout BinaryReader) throws {
        usableDimensions = try SIMD2(reader.readInt32(), reader.readInt32())
        northWestCell = try SIMD2(reader.readInt16(), reader.readInt16())
        southEastCell = try SIMD2(reader.readInt16(), reader.readInt16())
        let hasCamera = reader.bytesRemaining >= 12
        cameraMinHeight = try hasCamera ? reader.readFloat32() : nil
        cameraMaxHeight = try hasCamera ? reader.readFloat32() : nil
        cameraInitialPitch = try hasCamera ? reader.readFloat32() : nil
    }
}

/// ONAM: where this worldspace lies on its parent's world map.
nonisolated public struct WorldspaceMapOffset: Equatable, Sendable {
    public let scale: Float
    public let offset: SIMD3<Float>

    public init(scale: Float, offset: SIMD3<Float>) {
        self.scale = scale
        self.offset = offset
    }

    /// `(p - pivot) × scale + pivot + offset`, with the pivot's Z at 0. A scale of 0 or 1
    /// adds only the offset; a negative scale mirrors
    /// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).
    public func onParentMap(_ point: SIMD3<Float>, pivot: SIMD2<Float>) -> SIMD3<Float> {
        guard scale.isFinite, scale != 0, scale != 1 else { return point + offset }
        let centre = SIMD3(pivot, 0)
        return (point - centre) * scale + centre + offset
    }
}

/// One RNAM cell: the large references that load with it.
nonisolated public struct WorldspaceLargeReferenceCell: Equatable, Sendable {
    nonisolated public struct Reference: Equatable, Sendable {
        public let reference: FormID
        public let cell: SIMD2<Int16>
    }

    let cell: SIMD2<Int16>
    public let references: [Reference]

    init(_ reader: inout BinaryReader) throws {
        let y = try reader.readInt16()
        let x = try reader.readInt16()
        cell = SIMD2(x, y)
        let count = try Int(reader.readUInt32())
        var references: [Reference] = []
        for _ in 0 ..< count {
            let reference = try reader.readFormID()
            let refY = try reader.readInt16()
            let refX = try reader.readInt16()
            references.append(Reference(reference: reference, cell: SIMD2(refX, refY)))
        }
        self.references = references
    }

    /// The `RNAM` lists of one `WRLD` record, without the rest of the record.
    public static func decodeAll(record: ESMRecord) throws -> WorldspaceDetails {
        var fields = try RecordFields(record: record, type: "WRLD")
        var details = WorldspaceDetails()
        details.largeReferences = fields.readAll("RNAM") { try Self(&$0) }
        return details
    }
}

nonisolated public struct WorldspaceDetails: Equatable, Sendable {
    public var largeReferences: [WorldspaceLargeReferenceCell] = []
    /// MHDT, the coarse highest point of each quarter cell.
    public var maxHeights: WorldMaxHeights?
    /// WCTR.
    public internal(set) var fixedCenter: SIMD2<Int16>?
    /// LTMP, an LGTM.
    public internal(set) var interiorLighting: FormID?
    /// XLCN, an LCTN.
    public var location: FormID?
    /// NAM3, a WATR, and NAM4.
    public var lodWater: FormID?
    public var lodWaterHeight: Float?
    /// ICON.
    var mapImage: String?
    /// MODL, the world map's clouds.
    public internal(set) var cloudModel: ModelData?
    public var map: WorldspaceMapData?
    public internal(set) var mapOffset: WorldspaceMapOffset?
    /// NAMA.
    public var distantLODMultiplier: Float?
    /// NAM0 and NAM9, in game units.
    public internal(set) var boundsMin: SIMD2<Float>?
    public internal(set) var boundsMax: SIMD2<Float>?
    /// NNAM, unused by the game.
    var canopyShadow: String?
    var waterNoiseTexture: String?
    public internal(set) var waterEnvironmentMap: String?
    /// TNAM and UNAM.
    var hdLODDiffuseTexture: String?
    var hdLODNormalTexture: String?
    /// OFST, one uint32 per cell. Kept raw.
    var offsets: Data?

    /// The `MHDT` of one `WRLD` record, without the rest of the record.
    static func maxHeights(record: ESMRecord) throws -> WorldMaxHeights? {
        var fields = try RecordFields(record: record, type: "WRLD")
        return try maxHeights(&fields)
    }

    private static func maxHeights(_ fields: inout RecordFields) throws -> WorldMaxHeights? {
        try fields.bytes("MHDT").map(WorldMaxHeights.init(data:))
    }

    static func decode(record: ESMRecord) throws -> (Self, FieldTally) {
        var fields = try RecordFields(record: record, type: "WRLD")
        let decodedByWorldspace: [FourCC] = [
            "EDID", "FULL", "WNAM", "PNAM", "CNAM", "NAM2", "DNAM", "DATA", "ZNAM", "XEZN"
        ]
        for type in decodedByWorldspace {
            fields.markUsedAll(type)
        }
        var details = Self()
        details.largeReferences = fields.readAll("RNAM") { try WorldspaceLargeReferenceCell(&$0) }
        details.maxHeights = try maxHeights(&fields)
        details.fixedCenter = fields.read("WCTR") { try SIMD2($0.readInt16(), $0.readInt16()) }
        details.interiorLighting = fields.formID("LTMP")
        details.location = fields.formID("XLCN")
        details.lodWater = fields.formID("NAM3")
        details.lodWaterHeight = fields.float("NAM4")
        details.mapImage = fields.zstring("ICON")
        details.cloudModel = fields.model()
        details.map = fields.read("MNAM") { try WorldspaceMapData(&$0) }
        details.mapOffset = fields.read("ONAM") { reader in
            try WorldspaceMapOffset(scale: reader.readFloat32(), offset: reader.readFloat3())
        }
        details.distantLODMultiplier = fields.float("NAMA")
        details.boundsMin = fields.read("NAM0") { try SIMD2($0.readFloat32(), $0.readFloat32()) }
        details.boundsMax = fields.read("NAM9") { try SIMD2($0.readFloat32(), $0.readFloat32()) }
        details.canopyShadow = fields.zstring("NNAM")
        details.waterNoiseTexture = fields.zstring("XNAM")
        details.waterEnvironmentMap = fields.zstring("XWEM")
        details.hdLODDiffuseTexture = fields.zstring("TNAM")
        details.hdLODNormalTexture = fields.zstring("UNAM")
        details.offsets = fields.bytes("OFST")
        return (details, fields.finish())
    }
}
