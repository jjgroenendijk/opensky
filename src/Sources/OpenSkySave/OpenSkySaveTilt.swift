// TILT chunk: each actor's ground tilt, which the `RDLT` transform entry does not hold. A
// side chunk, so an older build skips it and still loads the save. A dead actor writes
// none, so it loads level (docs/skyrim/actors/actor-tilt.md#when-the-tilt-is-reset).

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState

/// One actor's saved tilt, before it is laid onto its transform.
nonisolated struct SaveTiltEntry: Equatable, Sendable {
    let key: ReferenceKey
    let tilt: SIMD2<Float>
}

nonisolated enum OpenSkySaveTilt {
    /// Every transform with a tilt, in snapshot order. No tilt writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry -> SaveTiltEntry? in
            guard
                let transform = entry.delta.component(ReferenceTransformOverride.self),
                transform.tilt != .zero,
                entry.delta.component(ActorDeathState.self)?.isDead != true
            else { return nil }
            return SaveTiltEntry(key: entry.key, tilt: transform.tilt)
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.tilts) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for each in saved {
                payload.writeKey(each.key)
                payload.writeFloat32(each.tilt.x)
                payload.writeFloat32(each.tilt.y)
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveTiltEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("TILT entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumTiltEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.tilts
        )
        var entries: [SaveTiltEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let pitch = try reader.float32("TILT pitch")
            let roll = try reader.float32("TILT roll")
            entries.append(SaveTiltEntry(key: key, tilt: SIMD2(pitch, roll)))
        }
        return entries
    }

    /// Lays each tilt onto the transform of the same key. A key with no transform gains
    /// nothing, because the tilt belongs to a moved actor.
    static func merge(
        _ tilts: [SaveTiltEntry], into entries: [WorldStateSnapshotEntry]
    ) -> [WorldStateSnapshotEntry] {
        guard !tilts.isEmpty else { return entries }
        let byKey = Dictionary(tilts.map { ($0.key, $0.tilt) }) { _, last in last }
        return entries.map { entry in
            guard
                let tilt = byKey[entry.key],
                var transform = entry.delta.component(ReferenceTransformOverride.self)
            else { return entry }
            transform.tilt = tilt
            var delta = entry.delta
            delta.set(transform.erased)
            return WorldStateSnapshotEntry(key: entry.key, delta: delta)
        }
    }
}
