// ACRC chunk: the race a script gave each placed actor. Merged into the `RDLT` deltas by key.
// Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

/// One saved race, before it is merged back into the delta.
nonisolated struct SaveActorRaceEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let race: FormID
    /// Zero for a leveled actor, whose base is its own.
    let base: FormID?
}

nonisolated enum OpenSkySaveActorRace: Sendable {
    static let tag = OpenSkySaveFormat.ChunkTag.actorRaces

    /// Every changed race, in snapshot order. None writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(ActorRaceState.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, race) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt32(race.race.rawValue)
                payload.writeUInt32(race.base?.rawValue ?? 0)
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveActorRaceEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("ACRC entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumActorRaceEntrySize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        var entries: [SaveActorRaceEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try entries.append(SaveActorRaceEntry(
                key: OpenSkySaveEntryDecoder.decodeKey(&reader),
                cell: OpenSkySaveEntryDecoder.decodeCell(&reader),
                race: FormID(reader.uint32("ACRC race")),
                base: base(reader.uint32("ACRC base"))
            ))
        }
        return entries
    }

    private static func base(_ raw: UInt32) -> FormID? {
        raw == 0 ? nil : FormID(raw)
    }
}

nonisolated extension SaveActorRaceEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        ActorRaceState(race: race, base: base).erased
    }
}
