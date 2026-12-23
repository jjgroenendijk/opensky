// PTHF chunk: how often each actor's path failed at one spot, and the move that waits. Merged into
// the `RDLT` deltas
// by key. Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState
import simd

nonisolated struct SavePathFailureEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let state: PathFailureState
}

nonisolated enum OpenSkySavePathFailures {
    /// Which space the count belongs to, as one byte.
    private enum Space: UInt8 {
        case unknown = 0
        case interior = 1
        case worldspace = 2
    }

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(PathFailureState.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.pathFailures) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, state) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt8(UInt8(clamping: state.count))
                for value in [state.place.x, state.place.y, state.place.z] {
                    payload.writeFloat32(value)
                }
                switch state.space {
                case nil:
                    payload.writeUInt8(Space.unknown.rawValue)
                case let .interior(cell)?:
                    payload.writeUInt8(Space.interior.rawValue)
                    payload.writeUInt32(cell.rawValue)
                case let .worldspace(name)?:
                    payload.writeUInt8(Space.worldspace.rawValue)
                    payload.writeString(name)
                }
                write(state.move, into: &payload)
            }
        }
    }

    private static func write(_ move: PathFallbackMove?, into payload: inout BinaryWriter) {
        payload.writeUInt8(move == nil ? 0 : 1)
        guard let move else { return }
        for value in [move.point.x, move.point.y, move.point.z, move.radius, move.seconds] {
            payload.writeFloat32(value)
        }
    }

    static func decode(_ payload: Data) throws -> [SavePathFailureEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("PTHF entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumPathFailureEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.pathFailures
        )
        var entries: [SavePathFailureEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let failures = try Int(reader.uint8("PTHF count"))
            let place = try SIMD3(
                reader.float32("PTHF x"), reader.float32("PTHF y"), reader.float32("PTHF z")
            )
            let state = try PathFailureState(
                count: failures, place: place, space: space(&reader), move: move(&reader)
            )
            entries.append(SavePathFailureEntry(key: key, cell: cell, state: state))
        }
        return entries
    }

    private static func move(_ reader: inout SaveReader) throws -> PathFallbackMove? {
        let raw = try reader.uint8("PTHF move")
        guard raw <= 1 else { throw OpenSkySaveError.invalidValue(context: "PTHF move \(raw)") }
        guard raw == 1 else { return nil }
        return try PathFallbackMove(
            point: SIMD3(
                reader.float32("PTHF move x"), reader.float32("PTHF move y"),
                reader.float32("PTHF move z")
            ),
            radius: reader.float32("PTHF move radius"),
            seconds: reader.float32("PTHF move seconds")
        )
    }

    private static func space(_ reader: inout SaveReader) throws -> SceneSpace? {
        let raw = try reader.uint8("PTHF space")
        switch Space(rawValue: raw) {
        case .unknown?: return nil
        case .interior?: return try .interior(FormID(reader.uint32("PTHF interior")))
        case .worldspace?: return try .worldspace(reader.string("PTHF worldspace"))
        case nil: throw OpenSkySaveError.invalidValue(context: "PTHF space \(raw)")
        }
    }
}

nonisolated extension SavePathFailureEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}
