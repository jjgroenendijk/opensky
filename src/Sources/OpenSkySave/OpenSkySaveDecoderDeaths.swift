// DETH chunk: death state, merged into the `RDLT` deltas by `ReferenceKey`.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState

/// One actor's saved death, before it is merged back into the delta.
nonisolated struct SaveDeathEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let state: ActorDeathState
}

nonisolated enum OpenSkySaveDeathDecoder: Sendable {
    static func decodeDeaths(_ payload: Data) throws -> [SaveDeathEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("DETH entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumDeathEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.deaths
        )
        var entries: [SaveDeathEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try entries.append(decodeEntry(&reader))
        }
        return entries
    }

    // MARK: - Private

    private static func decodeEntry(_ reader: inout SaveReader) throws -> SaveDeathEntry {
        let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
        let isDead = try reader.uint8("DETH isDead") != 0
        let wasLooted = try reader.uint8("DETH wasLooted") != 0
        let transform = try decodeRestingTransform(&reader)
        let cut = try reader.uint8("DETH cut")
        guard cut <= 2 else { throw OpenSkySaveError.invalidValue(context: "DETH cut \(cut)") }
        let node = cut == 1 ? try reader.string("DETH severed node") : nil
        let headRest = try decodeRestingTransform(&reader)
        let state = ActorDeathState(
            isDead: isDead, restingTransform: transform, wasLooted: wasLooted,
            severedNode: node, severedHeadRest: headRest,
            wearsDecapitationArmour: cut == 2
        )
        return SaveDeathEntry(key: key, cell: cell, state: state)
    }

    private static func decodeRestingTransform(
        _ reader: inout SaveReader
    ) throws -> ReferenceTransformOverride? {
        guard try reader.uint8("DETH resting transform present") != 0 else { return nil }
        let position = try vector(&reader, named: "DETH resting position")
        let rotation = try vector(&reader, named: "DETH resting rotation")
        let scale = try reader.float32("DETH resting scale")
        return ReferenceTransformOverride(
            position: position, rotation: rotation, scale: scale
        )
    }

    private static func vector(
        _ reader: inout SaveReader,
        named name: String
    ) throws -> SIMD3<Float> {
        try SIMD3(
            reader.float32("\(name).x"),
            reader.float32("\(name).y"),
            reader.float32("\(name).z")
        )
    }
}

nonisolated extension SaveDeathEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}
