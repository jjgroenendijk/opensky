// APQL chunk: the qualities scripts gave apparatus records. Merged into the `RDLT` deltas
// by key. Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldState

nonisolated struct SaveApparatusQualityEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let qualities: ApparatusQualityState
}

nonisolated enum OpenSkySaveApparatusQuality: Sendable {
    private static let tag = OpenSkySaveFormat.ChunkTag.apparatusQualities

    /// Items ascend, so equal state gives equal bytes. No changed quality writes no chunk.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(ApparatusQualityState.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, qualities) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt32(UInt32(clamping: qualities.values.count))
                for (item, quality) in qualities.values.sorted(by: { $0.key < $1.key }) {
                    payload.writeUInt32(item)
                    payload.writeUInt32(UInt32(bitPattern: quality))
                }
            }
        }
    }

    static func decode(_ payload: Data) throws -> [SaveApparatusQualityEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("APQL entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumApparatusQualityEntrySize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        var entries: [SaveApparatusQualityEntry] = []
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let itemCount = try reader.uint32("APQL item count")
            try SaveCountCheck.validate(
                count: itemCount, minimumElementSize: 8, remaining: reader.bytesRemaining,
                chunk: tag
            )
            var values: [UInt32: Int32] = [:]
            for _ in 0 ..< itemCount {
                let item = try reader.uint32("APQL item")
                values[item] = try Int32(bitPattern: reader.uint32("APQL quality"))
            }
            entries.append(SaveApparatusQualityEntry(
                key: key, cell: cell, qualities: ApparatusQualityState(values: values)
            ))
        }
        return entries
    }
}

nonisolated extension SaveApparatusQualityEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        qualities.erased
    }
}
