// DYNG chunk: the actors whose `OnDeath` still waits.
// Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated enum OpenSkySaveDyingTimes {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (SavedDyingTime.self, OpenSkySaveFormat.ChunkTag.dyingTimes), entries, &writer
        ) { dying, payload in
            payload.writeFloat32(dying.secondsLeft)
            payload.writeUInt8(dying.killer == nil ? 0 : 1)
            if let killer = dying.killer {
                payload.writeKey(killer)
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<SavedDyingTime>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.dyingTimes,
            minimumSize: OpenSkySaveFormat.minimumDyingTimeEntrySize
        ) { reader in
            let seconds = try reader.float32("DYNG seconds")
            let killer = try reader.uint8("DYNG killer present") != 0
                ? OpenSkySaveEntryDecoder.decodeKey(&reader) : nil
            return SavedDyingTime(
                secondsLeft: seconds.isFinite ? max(0, seconds) : 0, killer: killer
            )
        }
    }
}
