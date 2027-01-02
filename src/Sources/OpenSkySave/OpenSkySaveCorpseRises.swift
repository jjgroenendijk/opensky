// CRIS chunk: the corpses that get up.
// Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyWorldState

nonisolated enum OpenSkySaveCorpseRises {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (SavedCorpseRise.self, OpenSkySaveFormat.ChunkTag.corpseRises), entries, &writer
        ) { rise, payload in
            payload.writeFloat32(rise.elapsed)
        }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<SavedCorpseRise>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.corpseRises,
            minimumSize: OpenSkySaveFormat.minimumCorpseRiseEntrySize
        ) { reader in
            let elapsed = try reader.float32("CRIS seconds")
            return SavedCorpseRise(elapsed: elapsed.isFinite ? max(0, elapsed) : 0)
        }
    }
}
