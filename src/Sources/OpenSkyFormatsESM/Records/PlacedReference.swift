// REFR placed reference: a base record at a world position, plus optional
// teleport, links, primitive, and ownership (XOWN, XRNK, XCNT). In Skyrim XOWN
// is a plain FormID. Layout and sources: docs/skyrim/formats/placed-references.md.

import Foundation
public import OpenSkyFormatsCore
import simd

nonisolated public struct PlacedReference: Sendable {
    /// DATA field: 24 bytes, positions in game units, rotations in radians
    /// (Skyrim world axes — see docs/skyrim/world/coordinates.md).
    public struct Placement: Equatable, Sendable {
        public let position: SIMD3<Float>
        public let rotation: SIMD3<Float>

        public init(position: SIMD3<Float>, rotation: SIMD3<Float>) {
            self.position = position
            self.rotation = rotation
        }
    }

    /// XTEL field: destination door reference + arrival transform + flags.
    /// xEdit names the FormID target "Door" but constrains it to REFR.
    public struct TeleportDestination: Equatable, Sendable {
        public let door: FormID
        public let placement: Placement
        let flags: TeleportDestinationFlags
    }

    public struct TeleportDestinationFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        static let noAlarm = TeleportDestinationFlags(rawValue: 0x0000_0001)
    }

    public let formID: FormID
    /// Record-header flag 0x800: hidden until a script or quest enables it.
    public let isInitiallyDisabled: Bool
    /// Record-header flag 0x4000_0000 (xEdit "No Respawn"): a cell reset leaves it alone.
    public var isNoRespawn = false
    /// Record-header flag 0x20000000 (xEdit "Don't Havok Settle"): its bodies keep their
    /// placed pose behind a loading screen.
    public var skipsSettling = false
    static let skipsSettlingFlag: UInt32 = 0x2000_0000
    /// Record-header flag 0x10000 (xEdit "Is Full LOD", "Never Fades" on a light): the full
    /// model draws at every distance in the worldspace.
    public var isFullLOD = false
    public static let fullLODFlag: UInt32 = 0x0001_0000
    /// See `ModelBase.onlyFadesInFlag`.
    public var onlyFadesIn = false
    /// Record-header flag 0x2000 (xEdit "Sky Marker" on an `XMarkerHeading`): a point in the
    /// air for a flyer.
    public var isSkyMarker = false
    public static let skyMarkerFlag: UInt32 = 0x0000_2000
    /// Record-header flag 0x100 (xEdit "Inaccessible" on a door): no route uses the door.
    public var isInaccessible = false
    public static let inaccessibleFlag: UInt32 = 0x0000_0100
    /// Header flag `0x20000` on a placed light: it does not light the landscape.
    public var lightSkipsLandscape = false
    public static let lightSkipsLandscapeFlag: UInt32 = 0x0002_0000
    /// Header flag `0x80` on a placed light: no light and no flame, only the model.
    public var lightIsOff = false
    public static let lightIsOffFlag: UInt32 = 0x0000_0080
    /// The running game made this reference; no record backs it.
    public private(set) var isMadeDuringPlay = false
    /// NAME — the base object this reference places.
    public let base: FormID
    /// DATA placement as decoded. `var` because a cell build lays a runtime
    /// transform over it first (`CellSceneBuilder.applyRuntimeState`).
    public var placement: Placement
    /// XSCL — uniform scale, defaulting to 1 when the field is absent. `var`
    /// for the same runtime-override reason as `placement`.
    public var scale: Float
    /// A model the runtime swapped in, such as a destruction stage's or the flight model of a
    /// stuck arrow; nil draws the base's.
    public var modelOverride: String?
    /// The destruction stage whose `BSDamageStage` nodes the model draws; nil draws all.
    public var damageStage: Int?
    /// XTEL — present only on teleporting door references.
    public let teleportDestination: TeleportDestination?
    /// XRDS — per-reference point-light radius override.
    public let lightRadius: Float?
    /// XEMI — LIGH/REGN emittance override; LIGH handled by lighting pass.
    public let emittance: FormID?
    /// XPRM — the primitive volume this reference encloses, nil when absent.
    /// Layout and decode policy live in `PlacedReferencePrimitive.swift`.
    public let primitive: Primitive?
    /// XLKR — every linked reference, in file order. The subrecord repeats,
    /// so this is an array rather than an optional; it is empty when the
    /// reference links to nothing. Read it through
    /// `linkedReference(keyword:)` rather than by index.
    public let linkedReferences: [LinkedReference]
    /// XOWN — the NPC_ or FACT that owns this reference; nil when unowned.
    /// Taking an owned item is theft, and an owned container is a crime scene.
    public let owner: FormID?
    /// XRNK — faction rank required to use the reference freely. Meaningful
    /// only when `owner` is a FACT; nil when the field is absent.
    public let ownerFactionRank: Int32?
    /// XCNT — how many of the base item this reference places. Nil when
    /// absent, which means one.
    public let itemCount: Int32?
    /// VMAD — Papyrus scripts attached directly to this placed reference.
    public let scriptData: ScriptData
    /// XLOC. Nil when the reference is not locked.
    public let lock: LockData?
    /// XESP.
    public let enableParent: EnableParent?
    /// The XMRK group. Nil when the reference is not a map marker.
    public let mapMarker: MapMarker?
    public let details: PlacedReferenceDetails
    /// Fields this decode does not read, and malformed shared subrecords.
    public let skipped: FieldTally

    /// The link `GetLinkedRef(akKeyword)` resolves to: the first entry tagged
    /// with `keyword`, or for `nil` the first untagged entry. Nil when none
    /// matches. Skyrim.esm never needs a tiebreak.
    public func linkedReference(keyword: FormID? = nil) -> FormID? {
        linkedReferences.first { $0.keyword == keyword }?.ref
    }

    public init(record: ESMRecord) throws {
        guard record.type == "REFR" else {
            throw ESMError.malformed("expected REFR record, got \(record.type)")
        }
        formID = FormID(record.formID)
        isInitiallyDisabled = record.isInitiallyDisabled

        var base: FormID?
        var placement: Placement?
        var optionals = Optionals()
        var scriptData = ScriptData(ownerType: record.type)
        var extras = PlacedReferenceExtras()
        var unread: [ESMField] = []
        for field in try record.fields() {
            switch field.type {
            case "NAME":
                var reader = BinaryReader(field.data)
                base = try FormID(reader.readUInt32())
            case "DATA":
                placement = try Self.decodePlacement(field.data)
            default:
                if
                    try !optionals.decode(field: field, reference: formID),
                    !extras.decode(field),
                    try !scriptData.decode(field: field)
                {
                    unread.append(field)
                }
            }
        }
        guard let base else {
            throw ESMError.malformed("REFR \(formID) has no NAME field")
        }
        guard let placement else {
            throw ESMError.malformed("REFR \(formID) has no DATA field")
        }
        self.base = base
        self.placement = placement
        scale = optionals.scale
        teleportDestination = optionals.teleportDestination
        lightRadius = optionals.lightRadius
        emittance = optionals.emittance
        primitive = optionals.primitive
        linkedReferences = optionals.linkedReferences
        owner = optionals.owner
        ownerFactionRank = optionals.ownerFactionRank
        itemCount = optionals.itemCount
        self.scriptData = scriptData
        lock = extras.lock
        enableParent = extras.enableParent
        mapMarker = extras.mapMarker
        let (details, detailTally) = PlacedReferenceDetails.decode(unread)
        self.details = details
        extras.tally.merge(detailTally)
        skipped = extras.tally
        readFlags(record.flags.rawValue)
    }

    private mutating func readFlags(_ flags: UInt32) {
        isNoRespawn = flags & 0x4000_0000 != 0
        skipsSettling = flags & Self.skipsSettlingFlag != 0
        isFullLOD = flags & Self.fullLODFlag != 0
        onlyFadesIn = flags & ModelBase.onlyFadesInFlag != 0
        isSkyMarker = flags & Self.skyMarkerFlag != 0
        isInaccessible = flags & Self.inaccessibleFlag != 0
        lightSkipsLandscape = flags & Self.lightSkipsLandscapeFlag != 0
        lightIsOff = flags & Self.lightIsOffFlag != 0
    }

    /// A reference the running game created. No record backs it, so all file
    /// fields are absent. `SpawnedReferenceIdentity` makes its `formID`, so
    /// raycasts and interaction treat it like an authored placement.
    public init(
        spawnedBase base: FormID,
        placement: Placement,
        scale: Float,
        count: Int32,
        formID: FormID
    ) {
        self.formID = formID
        isMadeDuringPlay = true
        isInitiallyDisabled = false
        self.base = base
        self.placement = placement
        self.scale = scale
        teleportDestination = nil
        lightRadius = nil
        emittance = nil
        primitive = nil
        linkedReferences = []
        owner = nil
        ownerFactionRank = nil
        itemCount = count
        scriptData = ScriptData(ownerType: "REFR")
        lock = nil
        enableParent = nil
        mapMarker = nil
        details = PlacedReferenceDetails()
        skipped = FieldTally()
    }

    /// Accumulator for the optional REFR subrecords. It exists so the field
    /// switch lives in its own function: `init(record:)` plus every optional
    /// case in one body runs past the cyclomatic-complexity limit, and every
    /// new subrecord would push it further.
    private struct Optionals {
        var scale: Float = 1
        var teleportDestination: TeleportDestination?
        var lightRadius: Float?
        var emittance: FormID?
        var primitive: Primitive?
        var linkedReferences: [LinkedReference] = []
        var owner: FormID?
        var ownerFactionRank: Int32?
        var itemCount: Int32?

        /// Decodes `field` when it is one of the optional subrecords and
        /// reports whether it was consumed; false leaves it to `ScriptData`.
        mutating func decode(field: ESMField, reference: FormID) throws -> Bool {
            switch field.type {
            case "XSCL":
                var reader = BinaryReader(field.data)
                scale = try Float(bitPattern: reader.readUInt32())
            case "XTEL":
                teleportDestination = try PlacedReference.decodeTeleport(
                    field, reference: reference
                )
            case "XRDS":
                lightRadius = try PlacedReference.decodeFloat(field.data)
            case "XEMI":
                emittance = try PlacedReference.decodeFormID(field.data)
            case "XPRM":
                primitive = try PlacedReference.decodePrimitive(field, reference: reference)
            case "XLKR":
                LinkedReference.append(field.data, to: &linkedReferences)
            case "XOWN":
                owner = try InventoryItemFields.optionalFormID(field)
            case "XRNK":
                ownerFactionRank = try PlacedReference.decodeInt32(field.data)
            case "XCNT":
                itemCount = try PlacedReference.decodeInt32(field.data)
            default:
                return false
            }
            return true
        }
    }

    /// DATA: position xyz then rotation xyz, all little-endian float32.
    private static func decodePlacement(_ data: Data) throws -> Placement {
        var reader = BinaryReader(data)
        return try Placement(
            position: SIMD3(
                Float(bitPattern: reader.readUInt32()),
                Float(bitPattern: reader.readUInt32()),
                Float(bitPattern: reader.readUInt32())
            ),
            rotation: SIMD3(
                Float(bitPattern: reader.readUInt32()),
                Float(bitPattern: reader.readUInt32()),
                Float(bitPattern: reader.readUInt32())
            )
        )
    }

    private static func decodeFloat(_ data: Data) throws -> Float? {
        guard data.count >= 4 else { return nil }
        var reader = BinaryReader(data)
        return try reader.readFloat32()
    }

    /// Reads a signed 32-bit count/rank word, or nil when the payload is too
    /// short to hold one — an unreadable XRNK/XCNT degrades to "not set".
    private static func decodeInt32(_ data: Data) throws -> Int32? {
        guard data.count >= 4 else { return nil }
        var reader = BinaryReader(data)
        return try Int32(bitPattern: reader.readUInt32())
    }

    private static func decodeFormID(_ data: Data) throws -> FormID? {
        guard data.count >= 4 else { return nil }
        var reader = BinaryReader(data)
        return try FormID(reader.readUInt32())
    }

    private static func decodeTeleport(
        _ field: ESMField,
        reference: FormID
    ) throws -> TeleportDestination {
        // UESP REFR + xEdit wbDefinitionsTES5.pas: exact 32-byte struct =
        // REFR FormID, position xyz, rotation xyz, uint32 flags.
        guard field.data.count == 32 else {
            throw ESMError.malformed(
                "REFR \(reference) XTEL has \(field.data.count) bytes, expected 32"
            )
        }
        var reader = BinaryReader(field.data)
        return try TeleportDestination(
            door: FormID(reader.readUInt32()),
            placement: Placement(
                position: SIMD3(
                    Float(bitPattern: reader.readUInt32()),
                    Float(bitPattern: reader.readUInt32()),
                    Float(bitPattern: reader.readUInt32())
                ),
                rotation: SIMD3(
                    Float(bitPattern: reader.readUInt32()),
                    Float(bitPattern: reader.readUInt32()),
                    Float(bitPattern: reader.readUInt32())
                )
            ),
            flags: TeleportDestinationFlags(rawValue: reader.readUInt32())
        )
    }
}
