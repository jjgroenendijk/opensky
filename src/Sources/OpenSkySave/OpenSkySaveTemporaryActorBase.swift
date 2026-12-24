// TABS chunk: the temporary bases of leveled actors. Merged into the `RDLT` deltas by
// key. Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState

/// One actor's saved base, before it is merged back into its delta.
nonisolated struct SaveTemporaryActorBaseEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let use: SaveTemporaryBaseUse
    let base: ReferenceKey
}

/// What the base is to the actor: its own, or the one a script placed it with.
nonisolated enum SaveTemporaryBaseUse: UInt8 {
    case own = 0
    case placedWith = 1
}

nonisolated enum OpenSkySaveTemporaryActorBase {
    /// Every actor with a temporary base, in snapshot order. None writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.flatMap { entry in
            let own = entry.delta.component(TemporaryActorBase.self)?.base
            let placedWith = entry.delta.component(PlacedTemporaryBase.self)?.base
            return [(SaveTemporaryBaseUse.own, own), (.placedWith, placedWith)]
                .compactMap { use, base in base.map { (entry, use, $0) } }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.temporaryActorBases) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, use, base) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt8(use.rawValue)
                payload.writeKey(base)
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveTemporaryActorBaseEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("TABS entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumTemporaryActorBaseEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.temporaryActorBases
        )
        var entries: [SaveTemporaryActorBaseEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let tag = try reader.uint8("TABS use")
            guard let use = SaveTemporaryBaseUse(rawValue: tag) else {
                throw OpenSkySaveError.invalidValue(context: "TABS use \(tag)")
            }
            let base = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            entries.append(SaveTemporaryActorBaseEntry(
                key: key, cell: cell, use: use, base: base
            ))
        }
        return entries
    }
}

nonisolated extension SaveTemporaryActorBaseEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        switch use {
        case .own: TemporaryActorBase(base: base).erased
        case .placedWith: PlacedTemporaryBase(base: base).erased
        }
    }
}
