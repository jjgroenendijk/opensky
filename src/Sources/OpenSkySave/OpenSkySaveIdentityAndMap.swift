// PIDN, MRKS, FOGS, PMRK, and PEXT chunks: the player's identity, map marker state, the
// local map fog, the custom marker, and the last place outside. Layout:
// docs/opensky/formats/save-player-chunks.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated extension OpenSkySaveFormat.ChunkTag {
    /// The player's race, sex, name, and face.
    static let playerIdentity = "PIDN"
    /// Map markers whose visible, discovered, or travel flags changed.
    static let mapMarkers = "MRKS"
    /// The local map's seen squares per unit, and the fully seen cells.
    static let localMapFog = "FOGS"
    /// The marker the player placed on the world map.
    static let playerSetMarker = "PMRK"
    /// Where the player stood just before they last moved inside.
    static let lastExteriorPlace = "PEXT"
}

nonisolated extension OpenSkySaveFormat {
    /// Key, cell tag, race, sex, and an empty name: the smallest PIDN entry.
    static let minimumIdentityEntrySize = 12
    static let minimumMarkerEntrySize = 9
    /// Key, cell, and two empty counts.
    static let minimumFogEntrySize = 13
    /// An interior cell's tag and FormID, the block, and four mask words. An exterior cell
    /// takes 4 bytes more.
    static let minimumFogRowSize = 39
    static let fogFullySeenRowSize = 8
    /// Key, an empty worldspace name, and three floats.
    static let minimumPlayerMarkerEntrySize = 21
}

nonisolated enum OpenSkySaveIdentityAndMapWriter {
    static func writeIdentityAndMap(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let identityTag = OpenSkySaveFormat.ChunkTag.playerIdentity
        OpenSkySaveStoryWriter.writeStory(
            (PlayerIdentityState.self, identityTag),
            entries,
            &writer
        ) { state, payload in
            payload.writeUInt32(state.race.rawValue)
            payload.writeUInt8(state.isFemale ? 1 : 0)
            payload.writeString(state.name)
            writeFace(state.face, into: &payload)
        }
        OpenSkySaveComplexionWriter.writeComplexions(entries, into: &writer)
        let markerTag = OpenSkySaveFormat.ChunkTag.mapMarkers
        OpenSkySaveStoryWriter
            .writeStory((MapMarkerState.self, markerTag), entries, &writer) { state, payload in
                let flags = (state.isVisible ? 1 : 0) | (state.isDiscovered ? 2 : 0)
                    | (state.canTravelTo ? 4 : 0)
                payload.writeUInt8(UInt8(flags))
            }
        let fogTag = OpenSkySaveFormat.ChunkTag.localMapFog
        OpenSkySaveStoryWriter
            .writeStory((LocalMapFogState.self, fogTag), entries, &writer) { state, payload in
                let rows = state.squares
                    .sorted { $0.key.saveOrder.lexicographicallyPrecedes($1.key.saveOrder) }
                payload.writeUInt32(UInt32(clamping: rows.count))
                for (unit, words) in rows {
                    payload.writeCell(unit.cell)
                    payload.writeUInt8(UInt8(bitPattern: unit.block.x))
                    payload.writeUInt8(UInt8(bitPattern: unit.block.y))
                    for word in 0 ..< 4 {
                        payload.writeUInt64(words[word])
                    }
                }
                let seen = state.fullySeen.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
                payload.writeUInt32(UInt32(clamping: seen.count))
                for cell in seen {
                    payload.writeUInt32(UInt32(bitPattern: cell.x))
                    payload.writeUInt32(UInt32(bitPattern: cell.y))
                }
            }
        let playerMarkerTag = OpenSkySaveFormat.ChunkTag.playerSetMarker
        OpenSkySaveStoryWriter.writeStory(
            (PlayerSetMapMarker.self, playerMarkerTag),
            entries,
            &writer
        ) { state, payload in
            writePlace(worldspace: state.worldspace, position: state.position, into: &payload)
        }
        let exteriorTag = OpenSkySaveFormat.ChunkTag.lastExteriorPlace
        OpenSkySaveStoryWriter.writeStory(
            (LastExteriorPlace.self, exteriorTag),
            entries,
            &writer
        ) { state, payload in
            writePlace(worldspace: state.worldspace, position: state.position, into: &payload)
        }
    }

    private static func writePlace(
        worldspace: String, position: SIMD3<Float>, into payload: inout BinaryWriter
    ) {
        payload.writeString(worldspace)
        for value in [position.x, position.y, position.z] {
            payload.writeFloat32(value)
        }
    }

    private static func writeFace(_ face: PlayerFace, into writer: inout BinaryWriter) {
        writer.writeUInt32(UInt32(clamping: face.morphs.count))
        face.morphs.forEach { writer.writeFloat32($0) }
        writer.writeUInt32(UInt32(clamping: face.parts.count))
        face.parts.forEach { writer.writeUInt32(UInt32(bitPattern: $0)) }
        writer.writeUInt32(UInt32(clamping: face.headParts.count))
        face.headParts.forEach { writer.writeUInt32($0.rawValue) }
        writer.writeUInt32(face.hairColor?.rawValue ?? 0)
        writer.writeUInt32(UInt32(clamping: face.tints.count))
        for tint in face.tints {
            writer.writeUInt16(tint.maskIndex)
            for channel in [tint.color.x, tint.color.y, tint.color.z, tint.color.w] {
                writer.writeUInt8(channel)
            }
            writer.writeFloat32(tint.strength)
        }
        writer.writeFloat32(face.weight)
        writer.writeFloat32(face.height)
    }
}

nonisolated extension LocalMapFogUnit {
    var saveOrder: [Int64] {
        cell.saveOrder + [Int64(block.x), Int64(block.y)]
    }
}

nonisolated extension CellSceneLocation {
    /// Exteriors before interiors, then by coordinate or FormID.
    var saveOrder: [Int64] {
        switch self {
        case let .exterior(cell): [0, Int64(cell.x), Int64(cell.y)]
        case let .interior(formID): [1, Int64(formID.rawValue)]
        }
    }
}

nonisolated extension OpenSkySaveStoryDecoder {
    static func decodeIdentities(_ payload: Data) throws
        -> [SaveStoryEntry<PlayerIdentityState>]
    {
        let tag = OpenSkySaveFormat.ChunkTag.playerIdentity
        return try decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumIdentityEntrySize
        ) { reader in
            let race = try FormID(reader.uint32("PIDN race"))
            let female = try reader.bool("PIDN sex")
            let name = try reader.string("PIDN name")
            return try PlayerIdentityState(
                race: race, isFemale: female, name: name, face: FaceAndFog.decodeFace(&reader)
            )
        }
    }

    static func decodeMarkers(_ payload: Data) throws -> [SaveStoryEntry<MapMarkerState>] {
        let tag = OpenSkySaveFormat.ChunkTag.mapMarkers
        return try decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumMarkerEntrySize
        ) { reader in
            let flags = try reader.uint8("MRKS flags")
            guard flags & ~0x07 == 0 else {
                throw OpenSkySaveError.invalidValue(context: "MRKS flags \(flags)")
            }
            return MapMarkerState(
                isVisible: flags & 1 != 0, isDiscovered: flags & 2 != 0, canTravelTo: flags & 4 != 0
            )
        }
    }

    static func decodeFog(_ payload: Data) throws -> [SaveStoryEntry<LocalMapFogState>] {
        try FaceAndFog.decodeFog(payload)
    }

    static func decodePlayerMarkers(_ payload: Data) throws
        -> [SaveStoryEntry<PlayerSetMapMarker>]
    {
        try decodePlaces(payload, tag: OpenSkySaveFormat.ChunkTag.playerSetMarker) {
            PlayerSetMapMarker(worldspace: $0, position: $1)
        }
    }

    static func decodeExteriorPlaces(_ payload: Data) throws
        -> [SaveStoryEntry<LastExteriorPlace>]
    {
        try decodePlaces(payload, tag: OpenSkySaveFormat.ChunkTag.lastExteriorPlace) {
            LastExteriorPlace(worldspace: $0, position: $1)
        }
    }

    /// A worldspace editor ID and a finite position.
    private static func decodePlaces<Value: WorldStateComponent>(
        _ payload: Data, tag: String, make: (String, SIMD3<Float>) -> Value
    ) throws -> [SaveStoryEntry<Value>] {
        try decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumPlayerMarkerEntrySize
        ) { reader in
            let worldspace = try reader.string("\(tag) worldspace")
            let position = try SIMD3(
                reader.float32("\(tag) x"), reader.float32("\(tag) y"), reader.float32("\(tag) z")
            )
            guard position.x.isFinite, position.y.isFinite, position.z.isFinite else {
                throw OpenSkySaveError.invalidValue(context: "\(tag) position is not finite")
            }
            return make(worldspace, position)
        }
    }

    private static func list<Element>(
        _ reader: inout SaveReader, _ context: String, size: Int,
        _ element: (inout SaveReader) throws -> Element
    ) throws -> [Element] {
        let count = try reader.uint32("\(context) count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: size, remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.playerIdentity
        )
        return try (0 ..< count).map { _ in try element(&reader) }
    }
}

extension OpenSkySaveStoryDecoder {
    /// Reads the player face and the local map fog.
    nonisolated enum FaceAndFog {}
}

nonisolated extension OpenSkySaveStoryDecoder.FaceAndFog {
    static func decodeFace(_ reader: inout SaveReader) throws -> PlayerFace {
        var face = PlayerFace()
        face.morphs = try OpenSkySaveStoryDecoder
            .list(&reader, "PIDN morphs", size: 4) { try $0.float32("PIDN morph") }
        face.parts = try OpenSkySaveStoryDecoder.list(&reader, "PIDN parts", size: 4) {
            try Int32(bitPattern: $0.uint32("PIDN part"))
        }
        face.headParts = try OpenSkySaveStoryDecoder.list(&reader, "PIDN head parts", size: 4) {
            try FormID($0.uint32("PIDN head part"))
        }
        let hair = try reader.uint32("PIDN hair color")
        face.hairColor = hair == 0 ? nil : FormID(hair)
        face.tints = try OpenSkySaveStoryDecoder.list(&reader, "PIDN tints", size: 10) { reader in
            let mask = try reader.uint16("PIDN tint mask")
            let color = try SIMD4(
                reader.uint8("PIDN tint r"), reader.uint8("PIDN tint g"),
                reader.uint8("PIDN tint b"), reader.uint8("PIDN tint a")
            )
            let strength = try reader.float32("PIDN tint strength")
            return PlayerTintLayer(maskIndex: mask, color: color, strength: strength)
        }
        face.weight = try reader.float32("PIDN weight")
        face.height = try reader.float32("PIDN height")
        guard face.weight.isFinite, face.height.isFinite, face.morphs.allSatisfy(\.isFinite) else {
            throw OpenSkySaveError.invalidValue(context: "PIDN holds a value that is not finite")
        }
        return face
    }

    static func decodeFog(_ payload: Data) throws -> [SaveStoryEntry<LocalMapFogState>] {
        let tag = OpenSkySaveFormat.ChunkTag.localMapFog
        return try OpenSkySaveStoryDecoder.decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumFogEntrySize
        ) { reader in
            let count = try reader.uint32("FOGS unit count")
            try SaveCountCheck.validate(
                count: count, minimumElementSize: OpenSkySaveFormat.minimumFogRowSize,
                remaining: reader.bytesRemaining, chunk: tag
            )
            var fog = LocalMapFogState()
            for _ in 0 ..< count {
                guard let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader) else {
                    throw OpenSkySaveError.invalidValue(context: "FOGS row without a cell")
                }
                let block = try SIMD2(
                    Int8(bitPattern: reader.uint8("FOGS block x")),
                    Int8(bitPattern: reader.uint8("FOGS block y"))
                )
                var words = SIMD4<UInt64>.zero
                for word in 0 ..< 4 {
                    words[word] = try reader.uint64("FOGS mask")
                }
                fog.squares[LocalMapFogUnit(cell: cell, block: block)] = words
            }
            let seen = try reader.uint32("FOGS fully seen count")
            try SaveCountCheck.validate(
                count: seen, minimumElementSize: OpenSkySaveFormat.fogFullySeenRowSize,
                remaining: reader.bytesRemaining, chunk: tag
            )
            for _ in 0 ..< seen {
                let x = try Int32(bitPattern: reader.uint32("FOGS cell x"))
                let y = try Int32(bitPattern: reader.uint32("FOGS cell y"))
                fog.fullySeen.insert(CellCoordinate(x: x, y: y))
            }
            return fog
        }
    }
}
