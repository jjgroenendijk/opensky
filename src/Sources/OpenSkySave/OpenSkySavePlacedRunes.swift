// RUNS chunk: the cast runes that wait on the ground, of every caster. Merged into the
// `RDLT` delta of the player. Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyWorldState

nonisolated struct SavePlacedRunesEntry: Equatable, Sendable {
    let state: PlacedRunesState

    var key: ReferenceKey {
        .player
    }
}

nonisolated enum OpenSkySavePlacedRunes: Sendable {
    private static let tag = OpenSkySaveFormat.ChunkTag.placedRunes
    private static let noHand = UInt8.max
    /// The magnitude, the area, and the duration of one spell entry.
    private static let strengthSize = 12

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let state = entries.first { $0.key == .player }?.delta.component(PlacedRunesState.self)
        guard let runes = state?.runes, !runes.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: runes.count))
            for rune in runes {
                write(rune, into: &payload)
            }
        }
    }

    private static func write(_ rune: SavedRune, into payload: inout BinaryWriter) {
        payload.writeKey(rune.spell)
        payload.writeKey(rune.caster)
        payload.writeUInt8(rune.hand?.rawValue ?? noHand)
        payload.writeUInt8(rune.flags.rawValue)
        payload.writeUInt32(UInt32(clamping: rune.strengths.count))
        for strength in rune.strengths {
            payload.writeFloat32(strength.magnitude)
            payload.writeUInt32(strength.area)
            payload.writeUInt32(strength.duration)
        }
        payload.writeFloat32(rune.position.x)
        payload.writeFloat32(rune.position.y)
        payload.writeFloat32(rune.position.z)
        payload.writeCell(rune.cell)
        payload.writeFloat32(rune.age)
        payload.writeUInt8(rune.countdown == nil ? 0 : 1)
        if let countdown = rune.countdown {
            payload.writeKey(countdown.trigger)
            payload.writeFloat32(countdown.remaining)
        }
    }

    static func decode(_ payload: Data) throws -> [SavePlacedRunesEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("RUNS rune count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumPlacedRuneSize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        var runes: [SavedRune] = []
        for _ in 0 ..< count {
            try runes.append(rune(&reader))
        }
        return [SavePlacedRunesEntry(state: PlacedRunesState(runes: runes))]
    }

    private static func rune(_ reader: inout SaveReader) throws -> SavedRune {
        var rune = try SavedRune(
            spell: OpenSkySaveEntryDecoder.decodeKey(&reader),
            caster: OpenSkySaveEntryDecoder.decodeKey(&reader)
        )
        rune.hand = try hand(&reader)
        rune.flags = try SavedRune.Flags(rawValue: reader.uint8("RUNS flags"))
        rune.strengths = try strengths(&reader)
        rune.position = try SIMD3(
            reader.float32("RUNS x"), reader.float32("RUNS y"), reader.float32("RUNS z")
        )
        rune.cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
        rune.age = try reader.float32("RUNS age")
        if try reader.uint8("RUNS countdown tag") != 0 {
            rune.countdown = try SavedRune.Countdown(
                trigger: OpenSkySaveEntryDecoder.decodeKey(&reader),
                remaining: reader.float32("RUNS countdown")
            )
        }
        return rune
    }

    private static func hand(_ reader: inout SaveReader) throws -> SpellHand? {
        let raw = try reader.uint8("RUNS hand")
        guard raw != noHand else { return nil }
        guard let hand = SpellHand(rawValue: raw) else {
            throw OpenSkySaveError.invalidValue(context: "RUNS hand \(raw) is unknown")
        }
        return hand
    }

    private static func strengths(
        _ reader: inout SaveReader
    ) throws -> [SavedRune.Strength] {
        let count = try reader.uint32("RUNS entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: strengthSize, remaining: reader.bytesRemaining,
            chunk: tag
        )
        var strengths: [SavedRune.Strength] = []
        for _ in 0 ..< count {
            try strengths.append(SavedRune.Strength(
                magnitude: reader.float32("RUNS magnitude"), area: reader.uint32("RUNS area"),
                duration: reader.uint32("RUNS duration")
            ))
        }
        return strengths
    }
}

nonisolated extension SavePlacedRunesEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        nil
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}
