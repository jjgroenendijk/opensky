// DIAL dialogue topic, followed by a type-7 child group of INFO records. SNAM
// is the subtype to trust; DATA's numeric subtype moved between game versions.
// Layout and sources: docs/skyrim/formats/dialogue.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct DialogueTopic: Sendable {
    public enum Category: Equatable, Sendable {
        case player
        case favor
        case scene
        case combat
        case favors
        case detection
        case service
        case miscellaneous
        case unknown(UInt8)

        init(rawValue: UInt8) {
            switch rawValue {
            case 0: self = .player
            case 1: self = .favor
            case 2: self = .scene
            case 3: self = .combat
            case 4: self = .favors
            case 5: self = .detection
            case 6: self = .service
            case 7: self = .miscellaneous
            default: self = .unknown(rawValue)
            }
        }
    }

    public private(set) var formID: FormID
    public let editorID: String?
    /// FULL, the player's topic text.
    public let name: LString?
    public let priority: Float
    public private(set) var owningBranch: FormID?
    public private(set) var owningQuest: FormID?
    public let doAllBeforeRepeating: Bool
    public let category: Category
    /// DATA's uint16 subtype. Kept for old records; `subtype` is reliable.
    public let legacySubtype: UInt16
    /// SNAM, the authoritative four-character subtype such as HELO or CUST.
    public let subtype: FourCC?
    /// TIFC, an allocation hint only. The store trusts the group contents.
    public let declaredInfoCount: Int?
    public let skipped: DialogueTally

    public init(record: ESMRecord, localized: Bool = false) throws {
        guard record.type == "DIAL" else {
            throw ESMError.malformed("expected DIAL record, got \(record.type)")
        }
        formID = FormID(record.formID)
        var contents = Contents(localized: localized)
        for field in try record.fields() {
            contents.decode(field: field)
        }
        editorID = contents.editorID
        name = contents.name
        priority = contents.priority
        owningBranch = contents.owningBranch
        owningQuest = contents.owningQuest
        doAllBeforeRepeating = contents.doAllBeforeRepeating
        category = contents.subtype.flatMap(Category.init(subtype:)) ?? contents.category
        legacySubtype = contents.legacySubtype
        subtype = contents.subtype
        declaredInfoCount = contents.declaredInfoCount
        skipped = contents.tally
    }
}

nonisolated extension DialogueTopic.Category {
    /// The game takes the category from SNAM and drops the one in DATA
    /// (docs/skyrim/formats/dialogue.md). Nil for a code the table lacks.
    init?(subtype: FourCC) {
        guard let category = Self.bySubtype[subtype] else { return nil }
        self = category
    }

    private static let subtypes: [(Self, [FourCC])] = [
        (.player, ["CUST", "PFGT", "RUMO"]),
        (.favor, [
            "ASKF", "ASKG", "BRIB", "FAVO", "FLAT", "FOLL", "FRJT", "FVDL", "GIFF", "INTI", "SHRE"
        ]),
        (.scene, ["SCEN"]),
        (.combat, [
            "ACYI", "ALKL", "ASNC", "ASSA", "ATCK", "AVTH", "BASH", "BLED", "BLOC", "DETH",
            "FLEE", "GRST", "HIT_", "MUNC", "MURD", "PICC", "PICN", "POAT", "STEA", "STFN",
            "TAUT", "TRAN", "TRES", "VPEL", "VPES", "VPSL", "VPSS", "WTCR", "YIEL"
        ]),
        (.favors, [
            "AGRE", "FEXT", "FMAT", "FMDR", "FMLX", "FMNT", "FMRT", "FMXL", "MREF", "REFU", "SHOW"
        ]),
        (.detection, [
            "ALIL", "ALTC", "ALTN", "COLO", "COTN", "DFDA", "LOIL", "LOTC", "LOTN", "NOTA", "NOTC"
        ]),
        (.service, ["BAEX", "RCEX", "RECH", "REEX", "REPA", "SERU", "TRAI", "TRAV", "TREX"]),
        (.miscellaneous, [
            "ACAC", "BREA", "DEOB", "ENBZ", "EXBZ", "FIWE", "GBYE", "GRNT", "HELO", "IDAT",
            "IDLE", "JUMP", "KNOO", "LOOB", "LWBS", "NOTI", "OBCO", "OUTB", "PCPS", "PCSH",
            "PCSS", "PICT", "PIRN", "PURS", "STOF", "SWMW", "TITG", "ZKEY"
        ])
    ]

    private static let bySubtype: [FourCC: Self] = Dictionary(
        subtypes.flatMap { category, codes in codes.map { ($0, category) } },
        uniquingKeysWith: { first, _ in first }
    )
}

nonisolated extension DialogueTopic {
    public struct Contents: Sendable {
        public let localized: Bool
        public var editorID: String?
        public var name: LString?
        public var priority: Float = 0
        public var owningBranch: FormID?
        public var owningQuest: FormID?
        public var doAllBeforeRepeating = false
        public var category = Category.player
        public var legacySubtype: UInt16 = 0
        public var subtype: FourCC?
        public var declaredInfoCount: Int?
        public var tally = DialogueTally()

        public mutating func decode(field: ESMField) {
            do {
                if try decodeKnown(field: field) {
                    return
                }
                tally.note(.unknownField(field.type))
            } catch {
                tally.note(.malformedField(field.type))
            }
        }

        private mutating func decodeKnown(field: ESMField) throws -> Bool {
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID": editorID = try reader.readZString()
            case "FULL": name = try LString(field: field, localized: localized)
            case "PNAM": priority = try reader.readFloat32()
            case "BNAM": owningBranch = try Self.readReference(&reader)
            case "QNAM": owningQuest = try Self.readReference(&reader)
            case "DATA": try decodeData(field)
            case "SNAM": subtype = try reader.readFourCC()
            case "TIFC": declaredInfoCount = try Int(reader.readUInt32())
            default: return false
            }
            return true
        }

        /// DATA is four bytes in xEdit: bool, category, uint16 legacy subtype.
        private mutating func decodeData(_ field: ESMField) throws {
            guard field.data.count >= 4 else {
                throw BinaryReaderError.outOfBounds(
                    offset: 0,
                    count: 4,
                    available: field.data.count
                )
            }
            var reader = BinaryReader(field.data)
            doAllBeforeRepeating = try reader.readUInt8() != 0
            category = try Category(rawValue: reader.readUInt8())
            legacySubtype = try reader.readUInt16()
        }

        private static func readReference(_ reader: inout BinaryReader) throws -> FormID? {
            let value = try FormID(reader.readUInt32())
            return value.isNull ? nil : value
        }
    }
}

nonisolated extension DialogueTopic {
    /// A copy with every FormID it holds passed through `translate`.
    public func renumbered(_ translate: (FormID) -> FormID) -> DialogueTopic {
        var copy = self
        copy.formID = translate(formID)
        copy.owningBranch = owningBranch.map(translate)
        copy.owningQuest = owningQuest.map(translate)
        return copy
    }
}
