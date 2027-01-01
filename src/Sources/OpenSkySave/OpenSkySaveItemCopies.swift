// ICPY chunk: every distinct item copy per owner, merged into the `RDLT` deltas by
// `ReferenceKey` after `TMPR`, so it replaces the level-only state for that owner.
// `ItemCopyState.init` drops plain copies, so no content error fails a load.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveItemCopies: Sendable {
    private static let hasCharge: UInt8 = 1
    private static let hasEnchantment: UInt8 = 2
    private static let hasName: UInt8 = 4
    private static let hasPoison: UInt8 = 8
    private static let isChosen: UInt8 = 16
    private static let hasQuestText: UInt8 = 32
    private static let hasOwner: UInt8 = 64
    private static let hasReference: UInt8 = 128

    /// Layout: docs/opensky/formats/save-actor-chunks.md#icpy-item-copies. Items ascend, so
    /// equal state gives equal bytes. Written are the owners with a copy `TMPR` cannot hold,
    /// and owners with no copy left, whose plugin copies would come back.
    static func write(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry -> (WorldStateSnapshotEntry, ItemCopyState)? in
            guard
                let state = entry.delta.component(ItemCopyState.self),
                state.isEmpty || state.copies.values.joined().contains(where: needsThisChunk)
            else { return nil }
            return (entry, state)
        }
        guard !saved.isEmpty else { return }
        let tag = OpenSkySaveFormat.ChunkTag.itemCopies
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, state) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                let items = state.copies.sorted { $0.key < $1.key }
                payload.writeUInt32(UInt32(clamping: items.count))
                for (item, copies) in items {
                    payload.writeUInt32(item)
                    payload.writeUInt32(UInt32(clamping: copies.count))
                    copies.forEach { write($0, into: &payload) }
                }
            }
            writeMarks(of: saved.map(\.1), into: &payload)
        }
    }

    static func decode(_ payload: Data) throws -> [SaveTemperedItemEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("ICPY entry count")
        try validate(count, OpenSkySaveFormat.minimumTemperedEntrySize, reader)
        var owners: [(key: ReferenceKey, cell: CellSceneLocation?)] = []
        var copies: [[UInt32: [ItemCopy]]] = []
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            owners.append((key, cell))
            try copies.append(decodeItems(&reader))
        }
        if reader.bytesRemaining > 0 {
            try decodeOutfits(&reader, into: &copies)
        }
        if reader.bytesRemaining > 0 {
            try decodeScripts(&reader, into: &copies)
        }
        return zip(owners, copies).map { owner, copies in
            SaveTemperedItemEntry(
                key: owner.key, cell: owner.cell, state: ItemCopyState(copies: copies)
            )
        }
    }

    /// The outfits, then the script keys. Each part is left out when nothing follows it.
    private static func writeMarks(of states: [ItemCopyState], into payload: inout BinaryWriter) {
        var marks: [[UInt32]] = []
        var scripts: [(place: [UInt32], key: ReferenceKey)] = []
        for (owner, state) in states.enumerated() {
            for (item, copies) in state.copies.sorted(by: { $0.key < $1.key }) {
                for (place, copy) in copies.enumerated() {
                    let position = [UInt32(owner), item, UInt32(place)]
                    if let outfit = copy.outfit {
                        marks.append(position + [outfit.rawValue])
                    }
                    if let script = copy.script {
                        scripts.append((position, script))
                    }
                }
            }
        }
        guard !marks.isEmpty || !scripts.isEmpty else { return }
        payload.writeUInt32(UInt32(clamping: marks.count))
        marks.joined().forEach { payload.writeUInt32($0) }
        guard !scripts.isEmpty else { return }
        payload.writeUInt32(UInt32(clamping: scripts.count))
        for script in scripts {
            script.place.forEach { payload.writeUInt32($0) }
            payload.writeKey(script.key)
        }
    }

    private static func decodeScripts(
        _ reader: inout SaveReader, into copies: inout [[UInt32: [ItemCopy]]]
    ) throws {
        let count = try reader.uint32("ICPY script count")
        try validate(count, OpenSkySaveFormat.itemOutfitMarkSize, reader)
        for _ in 0 ..< count {
            let owner = try Int(reader.uint32("ICPY script owner"))
            let item = try reader.uint32("ICPY script item")
            let place = try Int(reader.uint32("ICPY script copy"))
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            guard
                copies.indices.contains(owner),
                copies[owner][item]?.indices.contains(place) == true
            else { continue }
            copies[owner][item]?[place].script = key
        }
    }

    /// A mark whose copy is not there is skipped.
    private static func decodeOutfits(
        _ reader: inout SaveReader, into copies: inout [[UInt32: [ItemCopy]]]
    ) throws {
        let count = try reader.uint32("ICPY outfit count")
        try validate(count, OpenSkySaveFormat.itemOutfitMarkSize, reader)
        for _ in 0 ..< count {
            let owner = try Int(reader.uint32("ICPY outfit owner"))
            let item = try reader.uint32("ICPY outfit item")
            let place = try Int(reader.uint32("ICPY outfit copy"))
            let outfit = try FormID(reader.uint32("ICPY outfit"))
            guard
                copies.indices.contains(owner),
                copies[owner][item]?.indices.contains(place) == true
            else { continue }
            copies[owner][item]?[place].outfit = outfit
        }
    }

    private static func needsThisChunk(_ copy: ItemCopy) -> Bool {
        copy.soul != 0 || copy.charge != nil || copy.enchantment != nil || copy.name != nil
            || copy.poison != nil || copy.isChosen || copy.questText != nil
            || copy.owner != nil || copy.reference != nil || copy.outfit != nil
            || copy.script != nil
    }

    private static func write(_ copy: ItemCopy, into payload: inout BinaryWriter) {
        payload.writeUInt32(UInt32(bitPattern: copy.level))
        payload.writeUInt8(copy.soul)
        let flags = (copy.charge == nil ? 0 : hasCharge)
            | (copy.enchantment == nil ? 0 : hasEnchantment)
            | (copy.name == nil ? 0 : hasName)
            | (copy.poison == nil ? 0 : hasPoison)
            | (copy.isChosen ? isChosen : 0)
            | (copy.questText == nil ? 0 : hasQuestText)
            | (copy.owner == nil ? 0 : hasOwner)
            | (copy.reference == nil ? 0 : hasReference)
        payload.writeUInt8(flags)
        if let charge = copy.charge {
            payload.writeFloat32(charge)
        }
        if let enchantment = copy.enchantment {
            payload.writeUInt32(enchantment.rawValue)
        }
        if let name = copy.name {
            payload.writeString(name)
        }
        if let poison = copy.poison {
            payload.writeUInt32(poison.poison.rawValue)
            payload.writeUInt32(UInt32(bitPattern: poison.doses))
        }
        if let text = copy.questText {
            payload.writeUInt32(text.message?.rawValue ?? 0)
            payload.writeUInt32(text.quest.rawValue)
            payload.writeUInt32(text.run)
        }
        if let owner = copy.owner {
            payload.writeUInt32(owner.form.rawValue)
            payload.writeUInt32(owner.data)
        }
        if let reference = copy.reference {
            payload.writeKey(reference.key)
            payload.writeUInt32(UInt32(bitPattern: reference.count))
        }
    }

    private static func decodeItems(_ reader: inout SaveReader) throws -> [UInt32: [ItemCopy]] {
        let count = try reader.uint32("ICPY item count")
        try validate(count, OpenSkySaveFormat.minimumTemperedItemSize, reader)
        var items: [UInt32: [ItemCopy]] = [:]
        for _ in 0 ..< count {
            let item = try reader.uint32("ICPY item")
            let copies = try reader.uint32("ICPY copy count")
            try validate(copies, OpenSkySaveFormat.minimumItemCopySize, reader)
            for _ in 0 ..< copies {
                try items[item, default: []].append(decodeCopy(&reader))
            }
        }
        return items
    }

    private static func decodeCopy(_ reader: inout SaveReader) throws -> ItemCopy {
        let level = try Int32(bitPattern: reader.uint32("ICPY level"))
        let soul = try reader.uint8("ICPY soul")
        let flags = try reader.uint8("ICPY flags")
        var charge: Float?
        if flags & hasCharge != 0 {
            charge = try reader.float32("ICPY charge")
        }
        var enchantment: FormID?
        if flags & hasEnchantment != 0 {
            enchantment = try FormID(reader.uint32("ICPY enchantment"))
        }
        var copy = ItemCopy(level: level, soul: soul, charge: charge, enchantment: enchantment)
        if flags & hasName != 0 {
            copy.name = try reader.string("ICPY name")
        }
        if flags & hasPoison != 0 {
            copy.poison = try WeaponPoison(
                poison: FormID(reader.uint32("ICPY poison")),
                doses: Int32(bitPattern: reader.uint32("ICPY doses"))
            )
        }
        if flags & hasQuestText != 0 {
            let message = try reader.uint32("ICPY quest text message")
            copy.questText = try ItemQuestText(
                message: message == 0 ? nil : FormID(message),
                quest: FormID(reader.uint32("ICPY quest text quest")),
                run: reader.uint32("ICPY quest text run")
            )
        }
        if flags & hasOwner != 0 {
            copy.owner = try ItemOwner(
                form: FormID(reader.uint32("ICPY owner")),
                data: reader.uint32("ICPY owner data")
            )
        }
        if flags & hasReference != 0 {
            copy.reference = try ItemReference(
                key: OpenSkySaveEntryDecoder.decodeKey(&reader),
                count: Int32(bitPattern: reader.uint32("ICPY reference count"))
            )
        }
        copy.isChosen = flags & isChosen != 0
        return copy
    }

    private static func validate(_ count: UInt32, _ size: Int, _ reader: SaveReader) throws {
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: size,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.itemCopies
        )
    }
}
