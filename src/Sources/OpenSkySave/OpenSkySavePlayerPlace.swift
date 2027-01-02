// PLOC chunk: where the player stood when the game was saved, so a load puts the
// player back there. Layout: docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkySaveInterface

nonisolated extension OpenSkySaveFormat.ChunkTag {
    /// The player's cell, feet position, and facing.
    static let playerPlace = "PLOC"
}

nonisolated enum OpenSkySavePlayerPlaceWriter {
    static func writePlayerPlace(_ place: SavePlayerPlace, into writer: inout BinaryWriter) {
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.playerPlace) { payload in
            payload.writeCell(place.cell)
            for value in [place.feet.x, place.feet.y, place.feet.z, place.yaw] {
                payload.writeFloat32(value)
            }
            if place.worldspace != nil || place.zoom != nil {
                payload.writeString(place.worldspace ?? "")
            }
            if let zoom = place.zoom {
                payload.writeFloat32(zoom.target)
                payload.writeFloat32(zoom.saved)
                if let offset = zoom.offset {
                    let turn = zoom.freeTurn.map { [$0.x, $0.y] } ?? []
                    for value in [offset.x, offset.y, offset.z] + turn {
                        payload.writeFloat32(value)
                    }
                }
            }
        }
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// A missing cell or a value that is not finite is corruption, not a place.
    static func decodePlayerPlace(_ payload: Data) throws -> SavePlayerPlace {
        var reader = SaveReader(payload)
        guard let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader) else {
            throw OpenSkySaveError.invalidValue(context: "PLOC has no cell")
        }
        var values: [Float] = []
        for name in ["feet x", "feet y", "feet z", "yaw"] {
            try values.append(finite(name, from: &reader))
        }
        let worldspace = reader.isAtEnd ? "" : try reader.string("PLOC worldspace")
        let zoom = reader.isAtEnd ? nil : try cameraZoom(from: &reader)
        return SavePlayerPlace(
            cell: cell, feet: SIMD3(values[0], values[1], values[2]), yaw: values[3],
            worldspace: worldspace.isEmpty ? nil : worldspace, zoom: zoom
        )
    }

    private static func cameraZoom(from reader: inout SaveReader) throws -> SaveCameraZoom {
        let target = try finite("zoom", from: &reader)
        let saved = try finite("saved zoom", from: &reader)
        let offset = reader.isAtEnd ? nil : try SIMD3(
            finite("offset right", from: &reader), finite("offset forward", from: &reader),
            finite("offset up", from: &reader)
        )
        let freeTurn = reader.isAtEnd ? nil : try SIMD2(
            finite("free yaw", from: &reader), finite("free pitch", from: &reader)
        )
        return SaveCameraZoom(target: target, saved: saved, offset: offset, freeTurn: freeTurn)
    }

    private static func finite(_ name: String, from reader: inout SaveReader) throws -> Float {
        let value = try reader.float32("PLOC \(name)")
        guard value.isFinite else {
            throw OpenSkySaveError.invalidValue(context: "PLOC \(name) is \(value)")
        }
        return value
    }
}
