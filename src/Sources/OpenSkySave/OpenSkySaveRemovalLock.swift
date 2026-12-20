// EQLK chunk: the worn items scripts locked on with prevent removal. Merged into the
// `RDLT` deltas by key. Layout: docs/skyrim/saves/backups.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState

/// One actor's saved locks, before they are merged back into its delta.
nonisolated struct SaveRemovalLockEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let locks: ReferenceRemovalLocks
}

nonisolated enum OpenSkySaveRemovalLockWriter {
    /// Every actor with a lock, in snapshot order. No lock writes no chunk.
    static func writeRemovalLocks(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry in
            entry.delta.component(ReferenceRemovalLocks.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.removalLocks) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, locks) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt32(UInt32(clamping: locks.items.count))
                for item in locks.items {
                    payload.writeUInt32(item.rawValue)
                }
            }
        }
    }
}

nonisolated enum OpenSkySaveRemovalLockDecoder: Sendable {
    static func decodeRemovalLocks(_ payload: Data) throws -> [SaveRemovalLockEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("EQLK entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumRemovalLockEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.removalLocks
        )
        var entries: [SaveRemovalLockEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let itemCount = try reader.uint32("EQLK item count")
            try SaveCountCheck.validate(
                count: itemCount, minimumElementSize: 4, remaining: reader.bytesRemaining,
                chunk: OpenSkySaveFormat.ChunkTag.removalLocks
            )
            var items: [FormID] = []
            for _ in 0 ..< itemCount {
                try items.append(FormID(reader.uint32("EQLK item")))
            }
            entries.append(SaveRemovalLockEntry(
                key: key, cell: cell, locks: ReferenceRemovalLocks(items: items)
            ))
        }
        return entries
    }
}

nonisolated extension SaveRemovalLockEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        locks.erased
    }
}
