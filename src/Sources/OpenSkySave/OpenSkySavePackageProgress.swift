// PKRN chunk: where each loaded actor is in its package, and whether it flies. Merged into the
// `RDLT` deltas by key. Layout: docs/opensky/formats/save-actor-chunks.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

nonisolated struct SavePackageProgressEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let state: PackageProgressState
}

nonisolated enum OpenSkySavePackageProgress {
    private static let grounded: UInt8 = 1
    private static let flying: UInt8 = 2

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(PackageProgressState.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.packageProgress) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, state) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt8(state.flies.map { $0 ? flying : grounded } ?? 0)
                payload.writeUInt8(state.run == nil ? 0 : 1)
                if let run = state.run {
                    write(run, into: &payload)
                }
            }
        }
    }

    private static func write(_ run: SavedPackageRun, into payload: inout BinaryWriter) {
        payload.writeUInt32(run.package.rawValue)
        payload.writeUInt32(UInt32(clamping: run.steps.count))
        for step in run.steps {
            write(step, into: &payload)
        }
        payload.writeUInt32(UInt32(clamping: run.branches.count))
        for branch in run.branches {
            payload.writeUInt32(UInt32(clamping: branch.node))
            payload.writeUInt32(UInt32(clamping: branch.child))
        }
        payload.writeUInt32(UInt32(clamping: run.retries.count))
        for node in run.retries {
            payload.writeUInt32(UInt32(clamping: node))
        }
    }

    /// `PKTR` has steps of the same shape.
    static func write(_ step: SavedPackageStep, into payload: inout BinaryWriter) {
        payload.writeUInt32(UInt32(clamping: step.node))
        payload.writeUInt32(UInt32(clamping: step.stop))
        payload.writeUInt8(step.walksBack ? 1 : 0)
        payload.writeUInt8(step.isWaiting ? 1 : 0)
        payload.writeUInt8(step.seconds == nil ? 0 : 1)
        if let seconds = step.seconds {
            payload.writeFloat32(seconds)
        }
    }

    static func decode(_ payload: Data) throws -> [SavePackageProgressEntry] {
        var reader = SaveReader(payload)
        let count = try readCount(
            &reader, "PKRN entry count",
            size: OpenSkySaveFormat.minimumPackageProgressEntrySize
        )
        return try (0 ..< count).map { _ in
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let flight = try reader.uint8("PKRN flight")
            guard flight <= flying else {
                throw OpenSkySaveError.invalidValue(context: "PKRN flight \(flight)")
            }
            let run = try readFlag(&reader, "PKRN package flag") ? readRun(&reader) : nil
            return SavePackageProgressEntry(key: key, cell: cell, state: PackageProgressState(
                run: run, flies: flight == 0 ? nil : flight == flying
            ))
        }
    }

    private static func readRun(_ reader: inout SaveReader) throws -> SavedPackageRun {
        let package = try FormID(reader.uint32("PKRN package"))
        let steps = try (0 ..< readCount(&reader, "PKRN step count", size: 11)).map { _ in
            try readStep(&reader)
        }
        let branches = try (0 ..< readCount(&reader, "PKRN branch count", size: 8)).map { _ in
            try SavedPackageBranch(
                node: Int(reader.uint32("PKRN branch")), child: Int(reader.uint32("PKRN child"))
            )
        }
        let retries = try (0 ..< readCount(&reader, "PKRN retry count", size: 4)).map { _ in
            try Int(reader.uint32("PKRN retry"))
        }
        return SavedPackageRun(
            package: package, steps: steps, branches: branches, retries: retries
        )
    }

    static func readStep(_ reader: inout SaveReader) throws -> SavedPackageStep {
        try SavedPackageStep(
            node: Int(reader.uint32("package step")),
            stop: Int(reader.uint32("package step stop")),
            walksBack: readFlag(&reader, "package step walks back"),
            isWaiting: readFlag(&reader, "package step waits"),
            seconds: readFlag(&reader, "package step seconds flag")
                ? reader.float32("package step seconds") : nil
        )
    }

    private static func readCount(
        _ reader: inout SaveReader, _ context: String, size: Int
    ) throws -> Int {
        let count = try reader.uint32(context)
        try SaveCountCheck.validate(
            count: count, minimumElementSize: size, remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.packageProgress
        )
        return Int(count)
    }

    private static func readFlag(_ reader: inout SaveReader, _ context: String) throws -> Bool {
        let raw = try reader.uint8(context)
        guard raw <= 1 else { throw OpenSkySaveError.invalidValue(context: "\(context) \(raw)") }
        return raw == 1
    }
}

nonisolated extension SavePackageProgressEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}
