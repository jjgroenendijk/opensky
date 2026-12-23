// CMST chunk: the combat styles set on placed actors. Merged into the `RDLT` deltas by
// key. Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// One actor's saved style, before it is merged back into its delta.
nonisolated struct SaveCombatStyleEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let style: ReferenceCombatStyle
}

nonisolated enum OpenSkySaveCombatStyle {
    /// Every actor with a style of its own, in snapshot order. None writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(ReferenceCombatStyle.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.combatStyles) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, style) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeKey(style.style)
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveCombatStyleEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("CMST entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumCombatStyleEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.combatStyles
        )
        var entries: [SaveCombatStyleEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let style = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            entries.append(SaveCombatStyleEntry(
                key: key, cell: cell, style: ReferenceCombatStyle(style: style)
            ))
        }
        return entries
    }
}

nonisolated extension SaveCombatStyleEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        style.erased
    }
}
