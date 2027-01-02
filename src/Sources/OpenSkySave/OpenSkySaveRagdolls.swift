// RGDL chunk: the bodies of each corpse.
// Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyWorldState
import simd

nonisolated enum OpenSkySaveRagdolls {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (SavedRagdoll.self, OpenSkySaveFormat.ChunkTag.ragdolls), entries, &writer
        ) { ragdoll, payload in
            let bodies = ragdoll.bodies.prefix(Int(UInt8.max))
            payload.writeUInt8(UInt8(bodies.count))
            for body in bodies {
                write(body.position, &payload)
                for index in 0 ..< 4 {
                    payload.writeFloat32(body.rotation[index])
                }
                payload.writeUInt8(body.speeds == nil ? 0 : 1)
                if let speeds = body.speeds {
                    write(speeds.linear, &payload)
                    write(speeds.angular, &payload)
                }
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<SavedRagdoll>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.ragdolls,
            minimumSize: OpenSkySaveFormat.minimumRagdollEntrySize
        ) { reader in
            let count = try reader.uint8("RGDL body count")
            return try SavedRagdoll(bodies: (0 ..< count).map { _ in try body(&reader) })
        }
    }

    private static func body(_ reader: inout SaveReader) throws -> SavedRagdoll.Body {
        let position = try vector(&reader, "RGDL position")
        let turn = try vector(&reader, "RGDL rotation")
        let real = try reader.float32("RGDL rotation")
        let rotation = simd_quatf(vector: SIMD4(turn, real.isFinite ? real : 0))
        let isAwake = try reader.uint8("RGDL awake") != 0
        return try SavedRagdoll.Body(
            position: position,
            rotation: rotation.length > .ulpOfOne
                ? rotation.normalized.vector : SIMD4(0, 0, 0, 1),
            speeds: isAwake ? SavedRagdoll.Speeds(
                linear: vector(&reader, "RGDL speed"), angular: vector(&reader, "RGDL spin")
            ) : nil
        )
    }

    private static func write(_ value: SIMD3<Float>, _ payload: inout BinaryWriter) {
        for index in 0 ..< 3 {
            payload.writeFloat32(value[index])
        }
    }

    /// A number that is not finite reads as 0.
    private static func vector(
        _ reader: inout SaveReader, _ name: String
    ) throws -> SIMD3<Float> {
        var value = SIMD3<Float>.zero
        for index in 0 ..< 3 {
            let part = try reader.float32(name)
            value[index] = part.isFinite ? part : 0
        }
        return value
    }
}
