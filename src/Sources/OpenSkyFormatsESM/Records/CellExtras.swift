// CELL fields outside the lighting, water and ownership core: links to an
// image space, lock list and sky region, water extras, and raw height and
// occlusion data. Layout and sources: docs/skyrim/formats/world-records.md.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct CellExtras: Equatable, Sendable {
    nonisolated public struct WaterVelocity: Equatable, Sendable {
        public let velocity: SIMD3<Float>
        public let unknown: Float
    }

    /// XCIM, an IMGS.
    public var imageSpace: FormID?
    /// XILL, the lock list: an NPC_ or a FLST of them (docs/skyrim/world/locks.md#cell-lock-lists).
    public internal(set) var lockList: FormID?
    /// XCCM, a REGN whose sky and weather the interior shows.
    public internal(set) var skyRegion: FormID?
    /// XNAM.
    var waterNoiseTexture: String?
    /// XWEM.
    public internal(set) var waterEnvironmentMap: String?
    /// XWCN or XWCS, the declared XWCU count.
    var waterVelocityCount: UInt32?
    /// XWCU.
    var waterVelocities: [WaterVelocity] = []
    /// MHDT, the highest point of each square of the cell.
    public var maxHeights: CellMaxHeights?
    /// TVDT: one bit per node of the world's distant LOD tree
    /// (docs/skyrim/world/distant-lod.md#visibility-data). xEdit leaves it unnamed.
    public internal(set) var occlusionData: Data?
    /// LNAM, leftover flags that now live in XCLC.
    var legacyFlags: Data?

    /// Decodes a field this struct owns. Returns false for any other field.
    mutating func decode(field: ESMField) throws -> Bool {
        var reader = BinaryReader(field.data)
        switch field.type {
        case "XCIM": imageSpace = try reader.readFormID().nonNull
        case "XILL": lockList = try reader.readFormID().nonNull
        case "XCCM": skyRegion = try reader.readFormID().nonNull
        case "XNAM": waterNoiseTexture = try reader.readZString()
        case "XWEM": waterEnvironmentMap = try reader.readZString()
        case "XWCN", "XWCS": waterVelocityCount = try reader.readUInt32()
        case "XWCU":
            while reader.bytesRemaining >= 16 {
                let velocity = try reader.readFloat3()
                try waterVelocities.append(WaterVelocity(
                    velocity: velocity,
                    unknown: reader.readFloat32()
                ))
            }
        case "MHDT": maxHeights = try CellMaxHeights(data: field.data)
        case "TVDT": occlusionData = field.data
        case "LNAM": legacyFlags = field.data
        default: return false
        }
        return true
    }
}
