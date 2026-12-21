// RDLK chunk: the doors random doors linked to. Merged into the `RDLT` deltas by
// key. Layout: docs/skyrim/saves/backups.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// One saved link or search memory, before it is merged back into the delta.
nonisolated struct SaveDoorLinkEntry: Equatable, Sendable {
    let key: ReferenceKey
    var cell: CellSceneLocation?
    let content: Content

    nonisolated enum Content: Equatable, Sendable {
        case link(ReferenceDoorLink)
        case memory(RandomDoorMemory)
    }
}

nonisolated enum OpenSkySaveDoorLinkWriter {
    /// Every linked door, then every base with a search memory, in snapshot order. With
    /// neither, no chunk is written.
    static func writeDoorLinks(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let links = entries.compactMap { entry in
            entry.delta.component(ReferenceDoorLink.self).map { (entry, $0) }
        }
        let memories = entries.compactMap { entry in
            entry.delta.component(RandomDoorMemory.self).map { (entry.key, $0) }
        }
        guard !links.isEmpty || !memories.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.doorLinks) { payload in
            payload.writeUInt32(UInt32(clamping: links.count))
            for (entry, link) in links {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeKey(link.door)
            }
            payload.writeUInt32(UInt32(clamping: memories.count))
            for (key, memory) in memories {
                payload.writeKey(key)
                payload.writeUInt32(UInt32(clamping: memory.lastIndex))
            }
        }
    }
}

nonisolated enum OpenSkySaveDoorLinkDecoder: Sendable {
    static func decodeDoorLinks(_ payload: Data) throws -> [SaveDoorLinkEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("RDLK entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumDoorLinkEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.doorLinks
        )
        var entries: [SaveDoorLinkEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let door = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            entries.append(SaveDoorLinkEntry(
                key: key,
                cell: cell,
                content: .link(ReferenceDoorLink(door: door))
            ))
        }
        // A save from before the search memory ends here.
        guard !reader.isAtEnd else { return entries }
        let memoryCount = try reader.uint32("RDLK memory count")
        try SaveCountCheck.validate(
            count: memoryCount,
            minimumElementSize: OpenSkySaveFormat.minimumRandomDoorMemorySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.doorLinks
        )
        for _ in 0 ..< memoryCount {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let index = try reader.uint32("RDLK destination index")
            entries.append(SaveDoorLinkEntry(
                key: key, content: .memory(RandomDoorMemory(lastIndex: Int(index)))
            ))
        }
        return entries
    }
}

nonisolated extension SaveDoorLinkEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        switch content {
        case let .link(link): link.erased
        case let .memory(memory): memory.erased
        }
    }
}
