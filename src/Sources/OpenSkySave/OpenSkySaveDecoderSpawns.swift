// SPWN chunk: objects the game placed, merged into the `RDLT` deltas by
// `ReferenceKey`. A spawn usually has no `RDLT` entry of its own.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldState
import simd

/// One saved spawned object, before it is merged back into its delta.
nonisolated struct SaveSpawnEntry: Equatable, Sendable {
    let key: ReferenceKey
    var spawn: ReferenceSpawnState
}

nonisolated enum OpenSkySaveSpawnDecoder: Sendable {
    static func decodeSpawns(_ payload: Data) throws -> [SaveSpawnEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("SPWN entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumSpawnEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.spawnedReferences
        )
        var entries: [SaveSpawnEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try entries.append(decodeEntry(&reader))
        }
        guard reader.bytesRemaining > 0 else { return entries }
        for index in entries.indices {
            let worldspace = try reader.string("SPWN worldspace")
            entries[index].spawn.worldspace = worldspace.isEmpty ? nil : worldspace
        }
        guard reader.bytesRemaining > 0 else { return entries }
        for index in entries.indices {
            let model = try reader.string("SPWN model")
            entries[index].spawn.model = model.isEmpty ? nil : model
        }
        guard reader.bytesRemaining > 0 else { return entries }
        for index in entries.indices where try reader.bool("SPWN has dropper") {
            entries[index].spawn.dropper = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        }
        return entries
    }

    static func decodeLevels(_ payload: Data) throws -> [ReferenceKey: Int32] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("SPLV entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumSpawnLevelSize,
            remaining: reader.bytesRemaining, chunk: OpenSkySaveFormat.ChunkTag.spawnLevels
        )
        var levels: [ReferenceKey: Int32] = [:]
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            levels[key] = try Int32(bitPattern: reader.uint32("SPLV level"))
        }
        return levels
    }

    static func applying(
        _ levels: [ReferenceKey: Int32], to spawns: [SaveSpawnEntry]
    ) -> [SaveSpawnEntry] {
        spawns.map { entry in
            var entry = entry
            entry.spawn.levelModifier = levels[entry.key]
            return entry
        }
    }

    // MARK: - Private

    /// An entry whose cell tag says "absent" is rejected rather than defaulted:
    /// `ReferenceSpawnState` requires a cell because an object with none is not
    /// in the world, and inventing one would put a dropped item somewhere the
    /// player never stood.
    private static func decodeEntry(_ reader: inout SaveReader) throws -> SaveSpawnEntry {
        let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let base = try FormID(reader.uint32("SPWN base form ID"))
        guard let location = try OpenSkySaveEntryDecoder.decodeCell(&reader) else {
            throw OpenSkySaveError.invalidValue(
                context: "SPWN entry for \(key) names no cell"
            )
        }
        let position = try vector(&reader, "SPWN position")
        let rotation = try vector(&reader, "SPWN rotation")
        let scale = try reader.float32("SPWN scale")
        let count = try Int32(bitPattern: reader.uint32("SPWN count"))
        return SaveSpawnEntry(
            key: key,
            spawn: ReferenceSpawnState(
                base: base,
                location: location,
                placement: PlacedReference.Placement(position: position, rotation: rotation),
                scale: scale,
                count: count
            )
        )
    }

    private static func vector(
        _ reader: inout SaveReader,
        _ context: String
    ) throws -> SIMD3<Float> {
        let x = try reader.float32("\(context) x")
        let y = try reader.float32("\(context) y")
        let z = try reader.float32("\(context) z")
        return SIMD3(x, y, z)
    }
}

nonisolated extension SaveSpawnEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        spawn.location
    }

    var deltaComponent: WorldStateComponentValue? {
        spawn.erased
    }
}
