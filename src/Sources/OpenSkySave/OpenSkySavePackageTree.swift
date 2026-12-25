// PKTR chunk: the branches, the waiting steps, and the sandboxes of the packages in `PKRN`.
// Layout: docs/opensky/formats/save-actor-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated enum OpenSkySavePackageTree {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry -> (ReferenceKey, SavedPackageTree)? in
            entry.delta.component(PackageProgressState.self)?.run?.tree.map { (entry.key, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.packageTrees) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (key, tree) in saved {
                payload.writeKey(key)
                write(tree, into: &payload)
            }
        }
    }

    private static func write(_ tree: SavedPackageTree, into payload: inout BinaryWriter) {
        payload.writeUInt32(UInt32(clamping: tree.nodeCount))
        payload.writeUInt8(tree.isCompleted ? 1 : 0)
        payload.writeUInt8(tree.hasEnded ? 1 : 0)
        payload.writeUInt32(UInt32(clamping: tree.cursors.count))
        for (node, child) in tree.cursors.sorted(by: { $0.key < $1.key }) {
            payload.writeUInt32(UInt32(clamping: node))
            payload.writeUInt32(UInt32(clamping: child))
        }
        for children in [tree.live, tree.drawn] {
            payload.writeUInt32(UInt32(clamping: children.count))
            for (node, list) in children.sorted(by: { $0.key < $1.key }) {
                payload.writeUInt32(UInt32(clamping: node))
                write(list, into: &payload)
            }
        }
        for nodes in [tree.kept, tree.done, tree.unentered] {
            write(nodes, into: &payload)
        }
        payload.writeUInt32(UInt32(clamping: tree.held.count))
        for step in tree.held {
            OpenSkySavePackageProgress.write(step, into: &payload)
        }
        payload.writeUInt32(UInt32(clamping: tree.barrages.count))
        for barrage in tree.barrages {
            payload.writeUInt32(UInt32(clamping: barrage.node))
            payload.writeUInt32(UInt32(clamping: barrage.done))
            payload.writeUInt32(UInt32(clamping: barrage.attacksLeft))
        }
        payload.writeUInt32(UInt32(clamping: tree.sandboxes.count))
        for sandbox in tree.sandboxes {
            OpenSkySavePackageSandbox.write(sandbox, into: &payload)
        }
    }

    private static func write(_ nodes: [Int], into payload: inout BinaryWriter) {
        payload.writeUInt32(UInt32(clamping: nodes.count))
        for node in nodes {
            payload.writeUInt32(UInt32(clamping: node))
        }
    }

    static func decode(_ payload: Data) throws -> [ReferenceKey: SavedPackageTree] {
        var reader = SaveReader(payload)
        let count = try readCount(
            &reader, "PKTR entry count", size: OpenSkySaveFormat.minimumPackageTreeEntrySize
        )
        var trees: [ReferenceKey: SavedPackageTree] = [:]
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            trees[key] = try readTree(&reader)
        }
        return trees
    }

    /// A package in `progress` gets the rest of its tree.
    static func adding(
        _ trees: [ReferenceKey: SavedPackageTree], to progress: [SavePackageProgressEntry]
    ) -> [SavePackageProgressEntry] {
        guard !trees.isEmpty else { return progress }
        return progress.map { entry in
            var state = entry.state
            state.run?.tree = trees[entry.key]
            return SavePackageProgressEntry(key: entry.key, cell: entry.cell, state: state)
        }
    }

    private static func readTree(_ reader: inout SaveReader) throws -> SavedPackageTree {
        var tree = try SavedPackageTree(nodeCount: Int(reader.uint32("PKTR node count")))
        tree.isCompleted = try reader.bool("PKTR completed")
        tree.hasEnded = try reader.bool("PKTR ended")
        for _ in try 0 ..< readCount(&reader, "PKTR sequence count", size: 8) {
            let node = try Int(reader.uint32("PKTR sequence"))
            tree.cursors[node] = try Int(reader.uint32("PKTR child"))
        }
        tree.live = try readChildren(&reader)
        tree.drawn = try readChildren(&reader)
        tree.kept = try readNodes(&reader)
        tree.done = try readNodes(&reader)
        tree.unentered = try readNodes(&reader)
        tree.held = try (0 ..< readCount(&reader, "PKTR waiting count", size: 11)).map { _ in
            try OpenSkySavePackageProgress.readStep(&reader)
        }
        tree.barrages = try (0 ..< readCount(&reader, "PKTR barrage count", size: 12)).map { _ in
            try SavedPackageBarrage(
                node: Int(reader.uint32("PKTR barrage")), done: Int(reader.uint32("PKTR done")),
                attacksLeft: Int(reader.uint32("PKTR attacks"))
            )
        }
        let sandboxes = try readCount(
            &reader, "PKTR sandbox count", size: OpenSkySavePackageSandbox.minimumSize
        )
        tree.sandboxes = try (0 ..< sandboxes).map { _ in
            try OpenSkySavePackageSandbox.read(&reader)
        }
        return tree
    }

    private static func readChildren(_ reader: inout SaveReader) throws -> [Int: [Int]] {
        var children: [Int: [Int]] = [:]
        for _ in try 0 ..< readCount(&reader, "PKTR branch count", size: 8) {
            let node = try Int(reader.uint32("PKTR branch"))
            children[node] = try readNodes(&reader)
        }
        return children
    }

    private static func readNodes(_ reader: inout SaveReader) throws -> [Int] {
        try (0 ..< readCount(&reader, "PKTR node list", size: 4)).map { _ in
            try Int(reader.uint32("PKTR node"))
        }
    }

    static func readCount(
        _ reader: inout SaveReader, _ context: String, size: Int
    ) throws -> Int {
        let count = try reader.uint32(context)
        try SaveCountCheck.validate(
            count: count, minimumElementSize: size, remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.packageTrees
        )
        return Int(count)
    }
}
