// One decoder for the base records that are a named model (MSTT, TREE, FLOR,
// FURN, ACTI, TACT, CONT, DOOR, and the carryable items), plus their sound
// links. A DOOR's teleport data lives on the placed REFR, not here.
// Layout and sources: docs/skyrim/formats/world-records.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct ModelBase: Sendable {
    /// Record types this decoder accepts. A placed ARMO draws its `MOD2` world model,
    /// not the body pieces it puts on an actor.
    public static let supportedTypes: Set<FourCC> = [
        "MSTT", "TREE", "FLOR", "FURN", "ACTI", "TACT", "CONT", "DOOR",
        "MISC", "WEAP", "AMMO", "ALCH", "INGR", "BOOK", "KEYM", "SLGM", "APPA", "SCRL", "ARMO"
    ]

    /// The subset of `supportedTypes` whose references are loose world items:
    /// activating one takes it into an inventory. Read by
    /// `CellSceneBuilder.interactionAction(for:)` and by the take path, so both
    /// answer from one list.
    public static let itemTypes: Set<FourCC> = [
        "MISC", "WEAP", "AMMO", "ALCH", "INGR", "BOOK", "KEYM", "SLGM", "APPA", "SCRL", "ARMO"
    ]

    /// Sound links of an activator, door, or container, grouped by meaning.
    /// Each targets a SNDR. Field names differ per record: CONT closes with
    /// QNAM, not ANAM. Table: docs/skyrim/formats/world-records.md.
    public struct Sounds: Equatable, Sendable {
        /// One-shot on use-key activation. DOOR.SNAM, ACTI.VNAM, CONT.SNAM.
        public let activation: FormID?
        /// One-shot on close.
        /// DOOR.ANAM, CONT.QNAM.
        public let close: FormID?
        /// Continuous positional loop while in range. DOOR.BNAM, ACTI.SNAM, TACT.SNAM.
        public let loop: FormID?

        public init(activation: FormID? = nil, close: FormID? = nil, loop: FormID? = nil) {
            self.activation = activation
            self.close = close
            self.loop = loop
        }
    }

    public let formID: FormID
    public let recordType: FourCC
    public let editorID: String?
    /// FULL — in-game display name; localized plugins store a string-table ID.
    public let name: LString?
    /// ACTI and FLOR RNAM — custom activation verb such as "Mine" or "Place".
    public let activateTextOverride: LString?
    /// DOOR FNAM bit 1: the door opens when the player walks into its area.
    public let isAutomaticDoor: Bool
    /// DOOR FNAM bit 3: a quest route through the door costs `fMinimalUsePathingCost` more.
    public var isMinimalUseDoor = false
    /// DOOR FNAM bit 4: a sliding door does not cut the navmesh.
    public var isSlidingDoor = false
    /// DOOR FNAM bit 5, Do Not Open in Combat Search: a path in combat does not use the door.
    public var isClosedInCombat = false
    /// MODL — mesh path relative to Data/ (e.g. "meshes\\trees\\treepineforest01.nif").
    /// Nil for bases with no model (rare outside markers).
    public private(set) var modelPath: String?
    /// ARMO `MOD4`: the world model a female NPC owner's piece shows.
    public private(set) var femaleModelPath: String?
    /// Placed for the editor or for scripts; the game does not draw it.
    public let isEditorMarker: Bool
    /// Sound links for activator/door/container bases; nil when the record
    /// carries none of the decoded sound fields.
    public let sounds: Sounds?
    /// VMAD — Papyrus scripts attached to this activator-like base record.
    public let scriptData: ScriptData
    /// KSIZ + KWDA. A FURN crafting station names its workbench keyword here.
    public let keywords: KeywordList
    /// ACTI and FURN KNAM.
    public let interactionKeyword: FormID?
    /// FURN WBDT. Nil on other types and on furniture without the field.
    public let workbench: Workbench?
    /// FURN MNAM: the low 24 bits mark the mesh markers this record uses. Nil on other types.
    public let furnitureFlags: UInt32?
    /// The record header flags. FURN keeps Must Exit To Talk and Child Can Use here.
    public let headerFlags: UInt32
    /// Header flag "Obstacle": the reference cuts the navmesh
    /// (docs/skyrim/formats/navmesh.md#obstacle-references).
    public static let navmeshObstacleFlag: UInt32 = 0x0200_0000
    /// A water activator with `FNAM` bit 0x4 gets the rain ripple mesh
    /// (docs/skyrim/rendering/water.md#rain-and-wading).
    public var showsRainRipples: Bool {
        recordType == "ACTI" && details.waterType != nil && (details.flags ?? 0) & 0x4 != 0
    }

    /// The use of a base with an empty name is refused, except for a water type and a
    /// talking activator (docs/skyrim/world/interaction.md#refused-activations).
    public var refusesUseWithoutName: Bool {
        guard recordType != "TACT", details.waterType == nil else { return false }
        return name.map { $0 == .inline("") || $0.tableIDValue == 0 } ?? true
    }

    public var isNavmeshObstacle: Bool {
        headerFlags & Self.navmeshObstacleFlag != 0
    }

    /// Header flag of a base whose references never fade with distance
    /// (docs/skyrim/rendering/object-fade.md#the-alpha).
    public static let neverFadesFlag: UInt32 = 0x40

    /// Header flag of a base or a reference that does not fade out with distance.
    public static let onlyFadesInFlag: UInt32 = 0x8000

    public var neverFades: Bool {
        headerFlags & Self.neverFadesFlag != 0
    }

    public var onlyFadesIn: Bool {
        headerFlags & Self.onlyFadesInFlag != 0
    }

    /// FLOR and TREE produce. Nil when the record carries none of its fields.
    public let produce: HarvestProduce?
    /// TACT VNAM, a VTYP.
    public let voiceType: FormID?
    /// CONT DATA flags byte (docs/skyrim/formats/item-records.md#cont-contents).
    public let containerFlags: UInt8?
    /// CONT flag 0x01: open and close sounds play even when the model animates.
    public var containerAllowsSoundsWithAnimation: Bool {
        ContainerFlags(rawValue: containerFlags ?? 0).contains(.allowSoundsWhenAnimation)
    }

    public private(set) var details: ModelBaseDetails
    /// Fields this decoder does not read, and fields too short to read.
    public let skipped: FieldTally

    public init(record: ESMRecord, localized: Bool = false) throws {
        guard Self.supportedTypes.contains(record.type) else {
            let accepted = Self.supportedTypes.map(\.description).sorted().joined(separator: "/")
            throw ESMError.malformed(
                "expected one of \(accepted), got \(record.type)"
            )
        }
        formID = FormID(record.formID)
        recordType = record.type
        isEditorMarker = record.isEditorMarker
        headerFlags = record.flags.rawValue

        var fields = ModelBaseFields(ownerType: record.type)
        var rest = try RecordFields(
            record: record,
            types: Self.supportedTypes,
            localized: localized
        )
        for (index, field) in rest.fields.enumerated() {
            do {
                if try fields.decode(field: field, recordType: record.type, localized: localized) {
                    rest.markUsed(at: index)
                }
            } catch {
                rest.markUsed(at: index)
                rest.note(.malformedField(field.type))
            }
        }
        details = ModelBaseDetails.decode(&rest)
        editorID = fields.editorID
        name = fields.name
        activateTextOverride = fields.activateTextOverride
        // xEdit dev-4.1.6: DOOR FNAM bit 1 is Automatic.
        isAutomaticDoor = record.type == "DOOR" && fields.doorFlags & 0x02 != 0
        isMinimalUseDoor = record.type == "DOOR" && fields.doorFlags & 0x08 != 0
        isSlidingDoor = record.type == "DOOR" && fields.doorFlags & 0x10 != 0
        isClosedInCombat = record.type == "DOOR" && fields.doorFlags & 0x20 != 0
        modelPath = details.model?.path
        femaleModelPath = details.femaleModel?.path
        sounds = Self.buildSounds(
            activation: fields.activationSound,
            close: fields.closeSound,
            loop: fields.loopSound
        )
        scriptData = fields.scriptData
        keywords = fields.world.keywords
        interactionKeyword = fields.world.interactionKeyword
        workbench = fields.world.workbench
        furnitureFlags = fields.furnitureMarkers
        produce = fields.world.produce
        voiceType = fields.world.voiceType
        containerFlags = fields.world.containerFlags
        skipped = rest.finish()
    }

    /// Mutable accumulator for the field loop; keeps the switch out of init so
    /// the file stays inside the lint complexity limit.
    private struct ModelBaseFields {
        var editorID: String?
        var name: LString?
        var activateTextOverride: LString?
        var doorFlags: UInt8 = 0
        var furnitureMarkers: UInt32?
        var activationSound: FormID?
        var closeSound: FormID?
        var loopSound: FormID?
        var scriptData: ScriptData
        var world = ModelBaseWorldFields()

        init(ownerType: FourCC) {
            scriptData = ScriptData(ownerType: ownerType)
        }

        /// Returns false when no part of this decoder reads `field`.
        mutating func decode(
            field: ESMField, recordType: FourCC, localized: Bool
        ) throws -> Bool {
            guard try !scriptData.decode(field: field), try !world.decode(
                field: field,
                recordType: recordType
            ) else { return true }
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID":
                editorID = try reader.readZString()
            case "FULL":
                name = try LString(field: field, localized: localized)
            case "RNAM" where recordType == "ACTI" || recordType == "FLOR":
                activateTextOverride = try LString(field: field, localized: localized)
            case "FNAM" where recordType == "DOOR":
                doorFlags = try reader.readUInt8()
            case "MNAM" where recordType == "FURN":
                furnitureMarkers = try reader.readUInt32()
            default:
                // Sound links live in a separate helper to keep this decode
                // switch below the strict-lint cyclomatic-complexity cap.
                return try decodeSoundField(
                    field: field, recordType: recordType, reader: &reader
                )
            }
            return true
        }

        private mutating func decodeSoundField(
            field: ESMField, recordType: FourCC, reader: inout BinaryReader
        ) throws -> Bool {
            // Sound links — see Sounds doc for the per-type field authority.
            // All three are 4-byte optional FormIDs into SNDR (or SOUN legacy
            // marker; the director resolves that hop).
            switch (field.type, recordType) {
            case ("SNAM", "DOOR"):
                activationSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            case ("ANAM", "DOOR"):
                closeSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            case ("BNAM", "DOOR"):
                loopSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            case ("SNAM", "ACTI"), ("SNAM", "TACT"), ("SNAM", "MSTT"):
                loopSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            case ("VNAM", "ACTI"):
                activationSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            case ("SNAM", "CONT"):
                activationSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            case ("QNAM", "CONT"):
                closeSound = try Self.readOptionalFormID(&reader, size: field.data.count)
            default:
                return false
            }
            return true
        }

        private static func readOptionalFormID(
            _ reader: inout BinaryReader,
            size: Int
        ) throws -> FormID? {
            guard size == 4 else { return nil }
            let formID = try FormID(reader.readUInt32())
            return formID.isNull ? nil : formID
        }
    }

    /// Whether FURN `MNAM` turns on mesh marker `index`. A double bed's L and R
    /// records each turn on one side. True without `MNAM`.
    public func usesFurnitureMarker(_ index: Int) -> Bool {
        guard let furnitureFlags else { return true }
        guard (0 ..< 24).contains(index) else { return false }
        return furnitureFlags & (1 << UInt32(index)) != 0
    }

    private static func buildSounds(
        activation: FormID?, close: FormID?, loop: FormID?
    ) -> Sounds? {
        guard activation != nil || close != nil || loop != nil else { return nil }
        return Sounds(activation: activation, close: close, loop: loop)
    }
}

nonisolated extension ModelBase {
    /// This armour with its `TNAM` template's ground models, as the game copies them at
    /// load (docs/skyrim/formats/armor.md).
    public func inheritingModels(from template: ModelBase) -> ModelBase {
        var base = self
        base.details.model = template.details.model
        base.details.femaleModel = template.details.femaleModel
        base.modelPath = template.modelPath
        base.femaleModelPath = template.femaleModelPath
        return base
    }
}
