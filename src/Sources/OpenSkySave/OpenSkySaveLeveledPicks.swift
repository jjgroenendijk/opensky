// LVPK chunk: what the leveled lists of each placed actor and container gave when its
// cell froze them. It repeats the player level of `LVRL` and merges after it.
// Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated enum OpenSkySaveLeveledPicks: Sendable {
    private static let tag = OpenSkySaveFormat.ChunkTag.leveledPicks

    /// Requests ascend by list and count, so equal state gives equal bytes. No kept pick
    /// writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(LeveledRollState.self)
                .flatMap { $0.frozen.picks.isEmpty ? nil : (entry, $0.frozen) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, frozen) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt32(UInt32(clamping: frozen.playerLevel))
                write(frozen.picks, into: &payload)
            }
        }
    }

    private static func write(_ kept: KeptLeveledPicks, into payload: inout BinaryWriter) {
        let answers = kept.answers.sorted {
            ($0.key.list.rawValue, $0.key.count) < ($1.key.list.rawValue, $1.key.count)
        }
        payload.writeUInt32(UInt32(clamping: answers.count))
        for (request, picks) in answers {
            payload.writeUInt32(request.list.rawValue)
            payload.writeUInt32(UInt32(bitPattern: request.count))
            payload.writeUInt32(UInt32(clamping: picks.count))
            for pick in picks {
                write(pick, into: &payload)
            }
        }
    }

    private static func write(_ pick: LeveledPick, into payload: inout BinaryWriter) {
        let entry = pick.entry
        payload.writeUInt32(UInt32(bitPattern: pick.count))
        payload.writeUInt32(entry.reference.rawValue)
        payload.writeUInt32(UInt32(entry.level))
        payload.writeUInt32(entry.count)
        payload.writeUInt8(entry.condition == nil ? 0 : 1)
        guard let condition = entry.condition else { return }
        payload.writeUInt32(entry.owner?.rawValue ?? 0)
        payload.writeUInt32(entry.ownerCondition ?? 0)
        payload.writeFloat32(condition)
    }

    /// A level below 1 is dropped, so that reference rolls at the live level.
    static func decode(_ payload: Data) throws -> [SaveLeveledRollEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("LVPK entry count")
        try validate(count, OpenSkySaveFormat.minimumLeveledPicksEntrySize, reader)
        var entries: [SaveLeveledRollEntry] = []
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let level = try reader.uint32("LVPK player level")
            let picks = try decodePicks(&reader)
            guard level >= 1, let playerLevel = Int(exactly: level) else { continue }
            entries.append(SaveLeveledRollEntry(
                key: key, cell: cell, playerLevel: playerLevel, picks: picks
            ))
        }
        return entries
    }

    private static func decodePicks(_ reader: inout SaveReader) throws -> KeptLeveledPicks {
        var kept = KeptLeveledPicks()
        let requestCount = try reader.uint32("LVPK request count")
        try validate(requestCount, OpenSkySaveFormat.minimumLeveledPicksRequestSize, reader)
        for _ in 0 ..< requestCount {
            let list = try FormID(reader.uint32("LVPK list"))
            let asked = try Int32(bitPattern: reader.uint32("LVPK asked count"))
            let pickCount = try reader.uint32("LVPK pick count")
            try validate(pickCount, OpenSkySaveFormat.minimumLeveledPickSize, reader)
            var picks: [LeveledPick] = []
            for _ in 0 ..< pickCount {
                try picks.append(decodePick(&reader))
            }
            kept.keep(picks, of: list, count: asked)
        }
        return kept
    }

    private static func decodePick(_ reader: inout SaveReader) throws -> LeveledPick {
        let count = try Int32(bitPattern: reader.uint32("LVPK given count"))
        let reference = try FormID(reader.uint32("LVPK entry"))
        let level = try UInt16(clamping: reader.uint32("LVPK entry level"))
        let entry = try LeveledList.Entry(
            addedForm: reference, level: level, count: reader.uint32("LVPK entry count")
        )
        guard try reader.uint8("LVPK owner flag") != 0 else {
            return LeveledPick(entry: entry, count: count)
        }
        let owner = try reader.uint32("LVPK owner")
        return try LeveledPick(
            entry: entry.owned(
                by: owner == 0 ? nil : FormID(owner),
                ownerCondition: reader.uint32("LVPK owner condition"),
                condition: reader.float32("LVPK item condition")
            ),
            count: count
        )
    }

    private static func validate(
        _ count: UInt32, _ elementSize: Int, _ reader: SaveReader
    ) throws {
        try SaveCountCheck.validate(
            count: count, minimumElementSize: elementSize, remaining: reader.bytesRemaining,
            chunk: tag
        )
    }
}
