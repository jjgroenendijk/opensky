// GDCR chunk: the crimes each guard chases the player for.
// Layout: docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated struct SaveGuardCrimesEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let list: GuardCrimeList
}

nonisolated enum OpenSkySaveGuardCrimes {
    private static let tag = OpenSkySaveFormat.ChunkTag.guardCrimes

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(GuardCrimeList.self).map { (entry: entry, crimes: $0.crimes) }
        }.filter { !$0.crimes.isEmpty }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, crimes) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                let codes = crimes.compactMap { CrimeKind.counted.firstIndex(of: $0) }
                payload.writeUInt32(UInt32(clamping: codes.count))
                codes.forEach { payload.writeUInt8(UInt8(clamping: $0)) }
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveGuardCrimesEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("GDCR entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumGuardCrimesEntrySize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        return try (0 ..< count).map { _ in
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let crimes = try reader.uint32("GDCR crime count")
            try SaveCountCheck.validate(
                count: crimes, minimumElementSize: 1, remaining: reader.bytesRemaining, chunk: tag
            )
            let kinds = try (0 ..< crimes).compactMap { _ in
                let code = try Int(reader.uint8("GDCR crime"))
                return CrimeKind.counted.indices.contains(code) ? CrimeKind.counted[code] : nil
            }
            // The game reads the list in the other order.
            return SaveGuardCrimesEntry(
                key: key, cell: cell, list: GuardCrimeList(crimes: kinds.reversed())
            )
        }
    }
}

nonisolated extension SaveGuardCrimesEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        list.erased
    }
}
