// PKUN chunk: where the unloaded actors in `PKRN` began their packages, and the walks they are on.
// Layout: docs/opensky/formats/save-actor-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated enum OpenSkySavePackageUnloaded {
    /// The smallest path point: a place (25) and the arrival flag.
    private static let minimumPointSize = 26

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry -> (ReferenceKey, SavedUnloadedRun)? in
            entry.delta.component(PackageProgressState.self)?.run?.unloaded
                .map { (entry.key, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.packageUnloaded) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (key, run) in saved {
                payload.writeKey(key)
                write(run, into: &payload)
            }
        }
    }

    private static func write(_ run: SavedUnloadedRun, into payload: inout BinaryWriter) {
        write(run.start, into: &payload)
        payload.writeUInt8(run.walk == nil ? 0 : 1)
        if let walk = run.walk {
            write(walk.goal, into: &payload)
            payload.writeFloat32(walk.radius)
            payload.writeUInt32(UInt32(clamping: walk.points.count))
            for point in walk.points {
                write(point.place, into: &payload)
                payload.writeUInt8(point.isArrival ? 1 : 0)
            }
        }
        payload.writeUInt8(run.updatedAt == nil ? 0 : 1)
        if let updatedAt = run.updatedAt {
            payload.writeUInt64(updatedAt.bitPattern)
        }
        payload.writeUInt8(run.runs ? 1 : 0)
    }

    private static func write(_ place: SavedPackagePlace, into payload: inout BinaryWriter) {
        payload.writeCell(place.location)
        payload.writeString(place.worldspace ?? "")
        payload.writeFloat32(place.point.x)
        payload.writeFloat32(place.point.y)
        payload.writeFloat32(place.point.z)
        payload.writeFloat32(place.radius)
        write(place.heading, into: &payload)
        payload.writeUInt8(place.reference == nil ? 0 : 1)
        if let reference = place.reference {
            payload.writeKey(reference.key)
            payload.writeUInt8(reference.kind)
            write(reference.endHeading, into: &payload)
        }
    }

    private static func write(_ angle: Float?, into payload: inout BinaryWriter) {
        payload.writeUInt8(angle == nil ? 0 : 1)
        if let angle {
            payload.writeFloat32(angle)
        }
    }

    static func decode(_ payload: Data) throws -> [ReferenceKey: SavedUnloadedRun] {
        var reader = SaveReader(payload)
        let count = try readCount(
            &reader, "PKUN entry count", size: OpenSkySaveFormat.minimumPackageUnloadedEntrySize
        )
        var runs: [ReferenceKey: SavedUnloadedRun] = [:]
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            runs[key] = try readRun(&reader)
        }
        return runs
    }

    /// A package in `progress` gets the walk of its unloaded actor.
    static func adding(
        _ runs: [ReferenceKey: SavedUnloadedRun], to progress: [SavePackageProgressEntry]
    ) -> [SavePackageProgressEntry] {
        guard !runs.isEmpty else { return progress }
        return progress.map { entry in
            var state = entry.state
            state.run?.unloaded = runs[entry.key]
            return SavePackageProgressEntry(key: entry.key, cell: entry.cell, state: state)
        }
    }

    private static func readRun(_ reader: inout SaveReader) throws -> SavedUnloadedRun {
        let start = try readPlace(&reader)
        let walk = try reader.bool("PKUN walk flag") ? readWalk(&reader) : nil
        let updatedAt = try reader.bool("PKUN update flag")
            ? Double(bitPattern: reader.uint64("PKUN update")) : nil
        return try SavedUnloadedRun(
            start: start, walk: walk, updatedAt: updatedAt, runs: reader.bool("PKUN gait")
        )
    }

    private static func readWalk(_ reader: inout SaveReader) throws -> SavedPackageWalk {
        let goal = try readPlace(&reader)
        let radius = try reader.float32("PKUN walk radius")
        let count = try readCount(&reader, "PKUN point count", size: minimumPointSize)
        let points = try (0 ..< count).map { _ in
            try SavedPackageWalk.Point(
                place: readPlace(&reader), isArrival: reader.bool("PKUN arrival")
            )
        }
        return SavedPackageWalk(goal: goal, radius: radius, points: points)
    }

    private static func readPlace(_ reader: inout SaveReader) throws -> SavedPackagePlace {
        guard let location = try OpenSkySaveEntryDecoder.decodeCell(&reader) else {
            throw OpenSkySaveError.invalidValue(context: "PKUN place without a cell")
        }
        let worldspace = try reader.string("PKUN worldspace")
        let x = try reader.float32("PKUN x")
        let y = try reader.float32("PKUN y")
        let z = try reader.float32("PKUN z")
        var place = SavedPackagePlace(
            location: location, worldspace: worldspace.isEmpty ? nil : worldspace,
            point: SIMD3(x, y, z)
        )
        place.radius = try reader.float32("PKUN radius")
        place.heading = try readAngle(&reader)
        if try reader.bool("PKUN reference flag") {
            place.reference = try SavedPackagePlace.Reference(
                key: OpenSkySaveEntryDecoder.decodeKey(&reader),
                kind: reader.uint8("PKUN reference kind"), endHeading: readAngle(&reader)
            )
        }
        return place
    }

    private static func readAngle(_ reader: inout SaveReader) throws -> Float? {
        try reader.bool("PKUN heading flag") ? reader.float32("PKUN heading") : nil
    }

    private static func readCount(
        _ reader: inout SaveReader, _ context: String, size: Int
    ) throws -> Int {
        let count = try reader.uint32(context)
        try SaveCountCheck.validate(
            count: count, minimumElementSize: size, remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.packageUnloaded
        )
        return Int(count)
    }
}
