// PCPX chunk: the player's complexion, a face texture set the race menu picks.
// A sibling of PIDN, whose entries have no length, so appending a field there would
// break older readers. Layout: docs/opensky/formats/save-player-chunks.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated extension OpenSkySaveFormat.ChunkTag {
    /// The complexion texture set (`FTST`) per identity holder.
    static let playerComplexion = "PCPX"
}

nonisolated extension OpenSkySaveFormat {
    /// A plugin key with an empty name (1 + 2 + 4) and the texture set FormID (4).
    static let minimumComplexionEntrySize = 11
}

nonisolated enum OpenSkySaveComplexionWriter {
    static func writeComplexions(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry -> (ReferenceKey, FormID)? in
            entry.delta.component(PlayerIdentityState.self)?.face.faceTexture
                .map { (entry.key, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.playerComplexion) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (key, texture) in saved {
                payload.writeKey(key)
                payload.writeUInt32(texture.rawValue)
            }
        }
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// The identity, complexion, and map chunks; false for any other tag.
    static func applyIdentityAndMap(
        tag: String,
        payload: Data,
        to body: inout Body
    ) throws -> Bool {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.playerIdentity:
            body.side.identities = try OpenSkySaveStoryDecoder.decodeIdentities(payload)
        case OpenSkySaveFormat.ChunkTag.playerComplexion:
            body.side.complexions = try OpenSkySaveStoryDecoder.decodeComplexions(payload)
        case OpenSkySaveFormat.ChunkTag.mapMarkers:
            body.side.markers = try OpenSkySaveStoryDecoder.decodeMarkers(payload)
        case OpenSkySaveFormat.ChunkTag.localMapFog:
            body.side.fog = try OpenSkySaveStoryDecoder.decodeFog(payload)
        case OpenSkySaveFormat.ChunkTag.playerSetMarker:
            body.side.playerMarkers = try OpenSkySaveStoryDecoder.decodePlayerMarkers(payload)
        case OpenSkySaveFormat.ChunkTag.lastExteriorPlace:
            body.side.exteriorPlaces = try OpenSkySaveStoryDecoder.decodeExteriorPlaces(payload)
        default:
            return false
        }
        return true
    }
}

nonisolated extension OpenSkySaveStoryDecoder {
    static func decodeComplexions(_ payload: Data) throws -> [ReferenceKey: FormID] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("PCPX entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumComplexionEntrySize,
            remaining: reader.bytesRemaining, chunk: OpenSkySaveFormat.ChunkTag.playerComplexion
        )
        var complexions: [ReferenceKey: FormID] = [:]
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            complexions[key] = try FormID(reader.uint32("PCPX texture set"))
        }
        return complexions
    }

    /// Lays each complexion onto its `PIDN` identity; one without an identity is dropped.
    static func mergeComplexions(
        _ complexions: [ReferenceKey: FormID],
        into identities: [SaveStoryEntry<PlayerIdentityState>]
    ) -> [SaveStoryEntry<PlayerIdentityState>] {
        guard !complexions.isEmpty else { return identities }
        return identities.map { entry in
            guard let texture = complexions[entry.key] else { return entry }
            var state = entry.state
            state.face.faceTexture = texture
            return SaveStoryEntry(key: entry.key, cell: entry.cell, state: state)
        }
    }
}
