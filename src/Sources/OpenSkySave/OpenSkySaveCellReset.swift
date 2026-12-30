// CRST chunk: the game hour the player last left each cell and each encounter zone, and the
// hour of each zone's last reset.
// Merged into the player's `RDLT` delta. Layout: docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldState

/// The saved departures, before they are merged back into the player's delta.
nonisolated struct SaveCellResetLedger: Equatable, Sendable {
    let ledger: CellResetLedger
}

nonisolated enum OpenSkySaveCellResetWriter {
    /// The player's departures, ordered by cell. No departure writes no chunk.
    static func writeCellResets(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        guard
            let ledger = entries.first(where: { $0.key == .player })?
                .delta.component(CellResetLedger.self),
            !ledger.isEmpty
        else { return }
        let departures = ledger.departures.sorted {
            CellSceneLocation.isOrderedBefore($0.key, $1.key)
        }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.cellResets) { payload in
            payload.writeUInt32(UInt32(clamping: departures.count))
            for (cell, hours) in departures {
                payload.writeCell(cell)
                payload.writeUInt64(hours.bitPattern)
            }
            writeZones(ledger.zoneDepartures, into: &payload)
            writeZones(ledger.zoneResets, into: &payload)
        }
    }

    private static func writeZones(
        _ zones: [ReferenceKey: Double], into payload: inout BinaryWriter
    ) {
        payload.writeUInt32(UInt32(clamping: zones.count))
        for (zone, hours) in zones.sorted(by: { $0.key < $1.key }) {
            payload.writeKey(zone)
            payload.writeUInt64(hours.bitPattern)
        }
    }
}

nonisolated enum OpenSkySaveCellResetDecoder: Sendable {
    /// An absent cell or an hour that is no time is dropped, so that cell does not reset. A
    /// cell that a script flagged has an hour of minus infinity.
    static func decode(_ payload: Data) throws -> SaveCellResetLedger {
        var reader = SaveReader(payload)
        let count = try reader.uint32("CRST entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumCellResetEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.cellResets
        )
        var ledger = CellResetLedger()
        for _ in 0 ..< count {
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let hours = try Double(bitPattern: reader.uint64("CRST hours"))
            if let cell, hours.isFinite || hours == -.infinity {
                ledger.departures[cell] = hours
            }
        }
        ledger.zoneDepartures = try zones(&reader)
        ledger.zoneResets = try zones(&reader)
        return SaveCellResetLedger(ledger: ledger)
    }

    private static func zones(_ reader: inout SaveReader) throws -> [ReferenceKey: Double] {
        let count = try reader.uint32("CRST zone count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumCellResetZoneSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.cellResets
        )
        var zones: [ReferenceKey: Double] = [:]
        for _ in 0 ..< count {
            let zone = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let hours = try Double(bitPattern: reader.uint64("CRST zone hours"))
            if hours.isFinite {
                zones[zone] = hours
            }
        }
        return zones
    }
}

nonisolated extension SaveCellResetLedger: SaveDeltaComponentEntry {
    var key: ReferenceKey {
        .player
    }

    var deltaCell: CellSceneLocation? {
        nil
    }

    var deltaComponent: WorldStateComponentValue? {
        ledger.isEmpty ? nil : ledger.erased
    }
}
