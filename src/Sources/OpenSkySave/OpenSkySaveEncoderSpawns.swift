// SPWN chunk writing, in its own file because the encoder body is at its length limit.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldState

nonisolated enum OpenSkySaveSpawnsWriter {
    /// One spawned object paired with the snapshot entry it came from.
    private struct SpawnedObject {
        let key: ReferenceKey
        let spawn: ReferenceSpawnState
    }

    /// The `SPWN` chunk: every spawn component, in key order, with its key repeated. The
    /// cell is the component's `location` (where it is), not the delta's attribution cell.
    static func writeSpawnedReferences(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let spawned = entries.compactMap { entry -> SpawnedObject? in
            guard let spawn = entry.delta.component(ReferenceSpawnState.self) else { return nil }
            return SpawnedObject(key: entry.key, spawn: spawn)
        }
        guard !spawned.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.spawnedReferences) { payload in
            payload.writeUInt32(UInt32(clamping: spawned.count))
            for each in spawned {
                payload.writeKey(each.key)
                payload.writeUInt32(each.spawn.base.rawValue)
                payload.writeCell(each.spawn.location)
                writePlacement(each.spawn, into: &payload)
            }
            // After the entries, so that a save without the worldspaces or the models still loads.
            for each in spawned {
                payload.writeString(each.spawn.worldspace ?? "")
            }
            for each in spawned {
                payload.writeString(each.spawn.model ?? "")
            }
            for each in spawned {
                payload.writeUInt8(each.spawn.dropper == nil ? 0 : 1)
                if let dropper = each.spawn.dropper {
                    payload.writeKey(dropper)
                }
            }
        }
    }

    /// The `SPLV` chunk: the leveled difficulty of each spawned actor that has one.
    static func writeSpawnLevels(
        _ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter
    ) {
        let levels = entries.compactMap { entry in
            entry.delta.component(ReferenceSpawnState.self)?.levelModifier.map { (entry.key, $0) }
        }
        guard !levels.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.spawnLevels) { payload in
            payload.writeUInt32(UInt32(clamping: levels.count))
            for (key, level) in levels {
                payload.writeKey(key)
                payload.writeUInt32(UInt32(bitPattern: level))
            }
        }
    }

    /// Position, rotation, scale and count. Floats go out as their IEEE bit
    /// pattern through `writeFloat32`, so the bytes are an exact function of
    /// the state rather than of a decimal conversion.
    private static func writePlacement(
        _ spawn: ReferenceSpawnState,
        into writer: inout BinaryWriter
    ) {
        for vector in [spawn.placement.position, spawn.placement.rotation] {
            writer.writeFloat32(vector.x)
            writer.writeFloat32(vector.y)
            writer.writeFloat32(vector.z)
        }
        writer.writeFloat32(spawn.scale)
        writer.writeUInt32(UInt32(bitPattern: spawn.count))
    }
}
