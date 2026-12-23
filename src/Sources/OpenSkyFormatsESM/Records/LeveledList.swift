// LVLN, LVLI, and LVSP leveled lists, which share one entry layout. The roll is
// in `LeveledListRoll` (docs/skyrim/items/leveled-lists.md).
// Layout and sources: docs/skyrim/formats/actors.md (LVSP: shouts-equip-slots.md).

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct LeveledList: Sendable {
    /// LVLF flags (UESP LVLN/LVLI flag table).
    public struct Flags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        /// All entries at or below player level are candidates.
        public static let calculateFromAllLevels = Flags(rawValue: 0x01)
        /// Re-roll the list for each placed count instead of once.
        public static let calculateForEach = Flags(rawValue: 0x02)
        /// Use every entry — the list is a bundle, not alternatives
        /// (e.g. ArmorStormcloakSet: boots + cuirass + gauntlets + helmet).
        public static let useAll = Flags(rawValue: 0x04)
        /// Roll at the special loot level instead of the asked level (UESP LVLI).
        public static let specialLoot = Flags(rawValue: 0x08)
    }

    /// One LVLO entry: a uint16 level and a uint16 count, each followed by 2 bytes the game
    /// skips; an 8-byte entry counts 1 (docs/skyrim/formats/leveled-lists.md).
    public struct Entry: Hashable, Sendable {
        public let level: UInt16
        public let reference: FormID
        public let count: UInt32
        /// COED — owner (NPC_ or FACT), owner condition word, and item health.
        public internal(set) var owner: FormID?
        public internal(set) var ownerCondition: UInt32?
        public internal(set) var condition: Float?
    }

    public let formID: FormID
    /// Which of LVLN, LVLI or LVSP this list came from; the entry references
    /// mean different things in each.
    public let recordType: FourCC
    public let editorID: String?
    /// LVLD — percent chance the list resolves to nothing.
    public let chanceNone: UInt8
    public let flags: Flags
    public private(set) var entries: [Entry]
    public let bounds: ObjectBounds?
    /// LLCT — the entry count as written. Advisory; `entries` is what decoded.
    public let declaredEntryCount: UInt8?
    /// LVLG — a GLOB that overrides `chanceNone`.
    public let chanceNoneGlobal: FormID?
    /// LVLN only: the model the editor shows for the list.
    public let model: ModelData?

    /// The record types this decoder accepts.
    public static let recordTypes: Set<FourCC> = ["LVLN", "LVLI", "LVSP"]
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        guard Self.recordTypes.contains(record.type) else {
            throw ESMError.malformed("expected LVLN/LVLI/LVSP record, got \(record.type)")
        }
        var rest = try RecordFields(record: record, types: Self.recordTypes)
        let recordID = rest.formID
        formID = recordID
        recordType = record.type

        var editorID: String?
        var chanceNone: UInt8 = 0
        var flags = Flags()
        var entries: [Entry] = []
        try rest.readEach { field in
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID":
                editorID = try reader.readZString()
            case "LVLD":
                chanceNone = try reader.readUInt8()
            case "LVLF":
                flags = try Flags(rawValue: reader.readUInt8())
            case "LVLO":
                guard field.data.count >= 8 else {
                    throw ESMError.malformed(
                        "\(record.type) \(recordID) LVLO has \(field.data.count) bytes, "
                            + "expected 8 or 12"
                    )
                }
                let level = try reader.readUInt16()
                reader.skip(2)
                let reference = try FormID(reader.readUInt32())
                let count = try field.data.count >= 12 ? UInt32(reader.readUInt16()) : 1
                entries.append(Entry(level: level, reference: reference, count: count))
            case "COED":
                // Owner data for the entry just before it; no owner at full condition is none.
                guard !entries.isEmpty, field.data.count >= 12 else { return false }
                let owner = try FormID(reader.readUInt32()).nonNull
                let ownerCondition = try reader.readUInt32()
                let condition = try reader.readFloat32()
                guard owner != nil || condition != 1 else { return true }
                entries[entries.count - 1].owner = owner
                entries[entries.count - 1].ownerCondition = ownerCondition
                entries[entries.count - 1].condition = condition
            default:
                return false
            }
            return true
        }
        bounds = rest.bounds()
        declaredEntryCount = rest.uint8("LLCT")
        chanceNoneGlobal = rest.formID("LVLG")
        model = rest.model()
        skipped = rest.finish()
        self.editorID = editorID
        self.chanceNone = chanceNone
        self.flags = flags
        self.entries = entries
    }
}

nonisolated extension LeveledList.Entry {
    /// An entry a script adds with `AddForm`; it has no owner or item health.
    public init(addedForm reference: FormID, level: UInt16, count: UInt32) {
        self.init(level: level, reference: reference, count: count)
    }

    /// This entry with the `COED` data `owner`, `ownerCondition`, and `condition`.
    public func owned(
        by owner: FormID?, ownerCondition: UInt32, condition: Float
    ) -> LeveledList.Entry {
        var entry = self
        entry.owner = owner
        entry.ownerCondition = ownerCondition
        entry.condition = condition
        return entry
    }
}

nonisolated extension LeveledList {
    /// The list with `added` after its plugin entries.
    public func appending(_ added: [Entry]) -> LeveledList {
        var list = self
        list.entries += added
        return list
    }
}
