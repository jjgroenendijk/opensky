// ACHR placed actor: one NPC_ base at a world position, shaped like REFR.
// Layout and sources: docs/skyrim/formats/actors.md.

import Foundation
public import OpenSkyFormatsCore
import simd

nonisolated public struct PlacedActor: Sendable {
    public let formID: FormID
    /// NAME — the NPC_ base actor this reference places.
    public let base: FormID
    /// `DATA`, with the X and Y angles set to 0: the game never draws an actor's placed X and
    /// Y, and its runtime X and Y hold the ground tilt (docs/skyrim/actors/actor-tilt.md).
    public let placement: PlacedReference.Placement
    /// XSCL — uniform scale, defaulting to 1 when the field is absent.
    public let scale: Float
    /// Record-header flag 0x800 (UESP): the actor stays hidden until a quest
    /// or script enables it, so the renderer skips it.
    public let isInitiallyDisabled: Bool
    /// Record-header flag 0x4000_0000 (xEdit "No Respawn"): a cell reset leaves it alone.
    public var isNoRespawn = false
    /// Record-header flag 0x200.
    public var startsDead = false
    /// See `PlacedReference.skipsSettling`.
    public var skipsSettling = false
    /// VMAD — Papyrus scripts attached directly to this placed actor.
    public let scriptData: ScriptData
    /// XESP.
    public let enableParent: EnableParent?
    public let details: PlacedReferenceDetails
    /// Fields this decode does not read.
    public let skipped: FieldTally

    public init(
        copying actor: PlacedActor,
        placement: PlacedReference.Placement,
        scale: Float
    ) {
        formID = actor.formID
        base = actor.base
        self.placement = placement
        self.scale = scale
        isInitiallyDisabled = actor.isInitiallyDisabled
        isNoRespawn = actor.isNoRespawn
        startsDead = actor.startsDead
        skipsSettling = actor.skipsSettling
        scriptData = actor.scriptData
        enableParent = actor.enableParent
        details = actor.details
        skipped = actor.skipped
    }

    /// An actor the running game created. No record backs it, so all file fields are
    /// absent; `SpawnedReferenceIdentity` makes its `formID`.
    public init(
        spawnedBase base: FormID,
        placement: PlacedReference.Placement,
        scale: Float,
        formID: FormID,
        levelModifier: Int32? = nil
    ) {
        self.formID = formID
        self.base = base
        self.placement = placement
        self.scale = scale
        isInitiallyDisabled = false
        scriptData = ScriptData(ownerType: "ACHR")
        enableParent = nil
        var details = PlacedReferenceDetails()
        details.levelModifier = levelModifier
        self.details = details
        skipped = FieldTally()
    }

    public init(record: ESMRecord) throws {
        guard record.type == "ACHR" else {
            throw ESMError.malformed("expected ACHR record, got \(record.type)")
        }
        formID = FormID(record.formID)
        isInitiallyDisabled = record.isInitiallyDisabled
        isNoRespawn = record.flags.rawValue & 0x4000_0000 != 0
        startsDead = record.flags.rawValue & 0x200 != 0
        skipsSettling = record.flags.rawValue & PlacedReference.skipsSettlingFlag != 0

        var base: FormID?
        var placement: PlacedReference.Placement?
        var scale: Float = 1
        var scriptData = ScriptData(ownerType: record.type)
        var extras = PlacedReferenceExtras()
        var unread: [ESMField] = []
        for field in try record.fields() {
            var reader = BinaryReader(field.data)
            switch field.type {
            case "NAME":
                base = try FormID(reader.readUInt32())
            case "DATA":
                let position = try SIMD3(
                    Float(bitPattern: reader.readUInt32()),
                    Float(bitPattern: reader.readUInt32()),
                    Float(bitPattern: reader.readUInt32())
                )
                reader.skip(8)
                let heading = try Float(bitPattern: reader.readUInt32())
                placement = PlacedReference.Placement(
                    position: position, rotation: SIMD3(0, 0, heading)
                )
            case "XSCL":
                scale = try Float(bitPattern: reader.readUInt32())
            default:
                if !extras.decode(field), try !scriptData.decode(field: field) {
                    unread.append(field)
                }
            }
        }
        guard let base else {
            throw ESMError.malformed("ACHR \(formID) has no NAME field")
        }
        guard let placement else {
            throw ESMError.malformed("ACHR \(formID) has no DATA field")
        }
        self.base = base
        self.placement = placement
        self.scale = scale
        self.scriptData = scriptData
        enableParent = extras.enableParent
        let (details, detailTally) = PlacedReferenceDetails.decode(unread)
        self.details = details
        var tally = extras.tally
        tally.merge(detailTally)
        skipped = tally
    }
}
