// PKFN chunk: what the Find steps of the packages in `PKRN` found, and how far the later steps
// are with it. Layout: docs/opensky/formats/save-actor-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated enum OpenSkySavePackageFinds {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry -> (ReferenceKey, SavedPackageFinds)? in
            guard
                let finds = entry.delta.component(PackageProgressState.self)?.run?.finds,
                !finds.isEmpty
            else { return nil }
            return (entry.key, finds)
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.packageFinds) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (key, finds) in saved {
                payload.writeKey(key)
                write(finds, into: &payload)
            }
        }
    }

    private static func write(_ finds: SavedPackageFinds, into payload: inout BinaryWriter) {
        payload.writeUInt32(UInt32(clamping: finds.lists.count))
        for (input, list) in finds.lists.sorted(by: { $0.key < $1.key }) {
            payload.writeUInt8(UInt8(bitPattern: input))
            payload.writeUInt32(UInt32(clamping: list.count))
            for find in list {
                payload.writeKey(find.reference)
                payload.writeUInt32(find.item?.rawValue ?? 0)
                payload.writeUInt32(UInt32(clamping: find.count))
                payload.writeUInt8(find.place)
            }
        }
        payload.writeUInt32(UInt32(clamping: finds.targets.count))
        for target in finds.targets {
            payload.writeUInt32(UInt32(clamping: target.node))
            payload.writeUInt32(UInt32(clamping: target.index))
            payload.writeUInt32(UInt32(clamping: target.taken))
        }
    }

    static func decode(_ payload: Data) throws -> [ReferenceKey: SavedPackageFinds] {
        var reader = SaveReader(payload)
        let count = try readCount(
            &reader, "PKFN entry count", size: OpenSkySaveFormat.minimumPackageFindsEntrySize
        )
        var finds: [ReferenceKey: SavedPackageFinds] = [:]
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            finds[key] = try readFinds(&reader)
        }
        return finds
    }

    /// A package in `progress` gets what its Find steps found.
    static func adding(
        _ finds: [ReferenceKey: SavedPackageFinds], to progress: [SavePackageProgressEntry]
    ) -> [SavePackageProgressEntry] {
        guard !finds.isEmpty else { return progress }
        return progress.map { entry in
            guard let found = finds[entry.key], entry.state.run != nil else { return entry }
            var state = entry.state
            state.run?.finds = found
            return SavePackageProgressEntry(key: entry.key, cell: entry.cell, state: state)
        }
    }

    private static func readFinds(_ reader: inout SaveReader) throws -> SavedPackageFinds {
        var lists: [Int8: [SavedPackageFind]] = [:]
        for _ in try 0 ..< readCount(&reader, "PKFN list count", size: 5) {
            let input = try Int8(bitPattern: reader.uint8("PKFN data input"))
            lists[input] = try (0 ..< readCount(&reader, "PKFN thing count", size: 16)).map { _ in
                try readFind(&reader)
            }
        }
        let targets = try (0 ..< readCount(&reader, "PKFN step count", size: 12)).map { _ in
            try SavedPackageTarget(
                node: Int(reader.uint32("PKFN step")), index: Int(reader.uint32("PKFN target")),
                taken: Int(reader.uint32("PKFN taken"))
            )
        }
        return SavedPackageFinds(lists: lists, targets: targets)
    }

    private static func readFind(_ reader: inout SaveReader) throws -> SavedPackageFind {
        let reference = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let item = try reader.uint32("PKFN item")
        return try SavedPackageFind(
            reference: reference, item: item == 0 ? nil : FormID(item),
            count: Int(reader.uint32("PKFN count")), place: reader.uint8("PKFN place")
        )
    }

    private static func readCount(
        _ reader: inout SaveReader, _ context: String, size: Int
    ) throws -> Int {
        let count = try reader.uint32(context)
        try SaveCountCheck.validate(
            count: count, minimumElementSize: size, remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.packageFinds
        )
        return Int(count)
    }
}
