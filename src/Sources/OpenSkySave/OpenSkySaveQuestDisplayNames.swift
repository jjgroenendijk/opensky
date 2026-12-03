// QDNM chunk: the display names quest aliases gave references. Merged into the `RDLT`
// deltas by key. Layout: docs/formats/opensky-save.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// One saved display name, before it is merged back into the delta.
nonisolated struct SaveQuestDisplayNameEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let name: QuestDisplayName
}

nonisolated enum OpenSkySaveQuestDisplayNameWriter {
    /// Every reference with a display name, in snapshot order. None writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(QuestDisplayName.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.questDisplayNames) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, name) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt32(name.message?.rawValue ?? 0)
                payload.writeUInt32(name.quest.rawValue)
                payload.writeUInt32(name.run)
            }
        }
    }
}

nonisolated enum OpenSkySaveQuestDisplayNameDecoder: Sendable {
    /// A message of 0 is a name with no `MESG`.
    static func decode(_ payload: Data) throws -> [SaveQuestDisplayNameEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("QDNM entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumQuestDisplayNameEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questDisplayNames
        )
        var entries: [SaveQuestDisplayNameEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let message = try reader.uint32("QDNM message")
            let name = try QuestDisplayName(
                message: message == 0 ? nil : FormID(message),
                quest: FormID(reader.uint32("QDNM quest")),
                run: reader.uint32("QDNM run")
            )
            entries.append(SaveQuestDisplayNameEntry(key: key, cell: cell, name: name))
        }
        return entries
    }
}

nonisolated extension SaveQuestDisplayNameEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        name.erased
    }
}
