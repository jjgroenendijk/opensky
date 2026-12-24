// ACAU chunk: the actors to blame for what references do. Merged into the `RDLT` deltas by
// key. Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// One saved cause, before it is merged back into the delta.
nonisolated struct SaveActorCauseEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let cause: ReferenceActorCause
}

nonisolated enum OpenSkySaveActorCause {
    /// Every reference with a cause, in snapshot order. None writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(ReferenceActorCause.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.actorCauses) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, cause) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeKey(cause.actor)
                payload.writeFloat32(cause.position.x)
                payload.writeFloat32(cause.position.y)
                payload.writeFloat32(cause.position.z)
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveActorCauseEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("ACAU entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumActorCauseEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.actorCauses
        )
        var entries: [SaveActorCauseEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let actor = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let position = try SIMD3(
                reader.float32("ACAU x"), reader.float32("ACAU y"), reader.float32("ACAU z")
            )
            entries.append(SaveActorCauseEntry(
                key: key, cell: cell, cause: ReferenceActorCause(actor: actor, position: position)
            ))
        }
        return entries
    }
}

nonisolated extension SaveActorCauseEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        cause.erased
    }
}
