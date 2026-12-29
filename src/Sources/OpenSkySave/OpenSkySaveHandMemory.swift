// HNDM chunk: what an actor's hands get back later. Merged into the `RDLT` deltas by key.
// Layout: docs/opensky/formats/save.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldState

nonisolated struct SaveHandMemoryEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let memory: HandMemoryState
}

nonisolated enum OpenSkySaveHandMemory: Sendable {
    private static let tag = OpenSkySaveFormat.ChunkTag.handMemory

    private enum FormTag: UInt8 {
        case none = 0
        case item = 1
        case spell = 2
    }

    /// The hands as last seen are not state: the first check after a load reads them again.
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        let saved = entries.compactMap { entry in
            entry.delta.component(HandMemoryState.self).map { (entry, $0) }
        }.filter(\.1.holdsSomething)
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, memory) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                write(memory.remembered, into: &payload)
                write(memory.underBound, into: &payload)
                payload.writeUInt8(memory.aside == nil ? 0 : 1)
                if let aside = memory.aside {
                    write(aside.left.map(HeldForm.spell), into: &payload)
                    write(aside.right.map(HeldForm.spell), into: &payload)
                    write(aside.remembered, into: &payload)
                }
            }
        }
    }

    private static func write(_ forms: HeldForms, into writer: inout BinaryWriter) {
        write(forms.left, into: &writer)
        write(forms.right, into: &writer)
    }

    private static func write(_ form: HeldForm?, into writer: inout BinaryWriter) {
        switch form {
        case nil: writer.writeUInt8(FormTag.none.rawValue)
        case let .item(item):
            writer.writeUInt8(FormTag.item.rawValue)
            writer.writeUInt32(item.rawValue)
        case let .spell(spell):
            writer.writeUInt8(FormTag.spell.rawValue)
            writer.writeKey(spell)
        }
    }

    static func decode(_ payload: Data) throws -> [SaveHandMemoryEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("HNDM entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumHandMemoryEntrySize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        var entries: [SaveHandMemoryEntry] = []
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            var memory = try HandMemoryState(remembered: forms(&reader))
            memory.underBound = try forms(&reader)
            if try reader.uint8("HNDM beast form tag") != 0 {
                memory.aside = try HandsAside(
                    left: spell(&reader), right: spell(&reader), remembered: forms(&reader)
                )
            }
            entries.append(SaveHandMemoryEntry(key: key, cell: cell, memory: memory))
        }
        return entries
    }

    private static func forms(_ reader: inout SaveReader) throws -> HeldForms {
        try HeldForms(left: form(&reader), right: form(&reader))
    }

    private static func spell(_ reader: inout SaveReader) throws -> ReferenceKey? {
        guard case let .spell(key) = try form(&reader) else { return nil }
        return key
    }

    private static func form(_ reader: inout SaveReader) throws -> HeldForm? {
        let raw = try reader.uint8("HNDM form tag")
        switch FormTag(rawValue: raw) {
        case .some(.none): return nil
        case .item: return try .item(FormID(reader.uint32("HNDM item")))
        case .spell: return try .spell(OpenSkySaveEntryDecoder.decodeKey(&reader))
        case nil: throw OpenSkySaveError.invalidValue(context: "HNDM form tag \(raw) is unknown")
        }
    }
}

nonisolated extension SaveHandMemoryEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        memory.erased
    }
}
