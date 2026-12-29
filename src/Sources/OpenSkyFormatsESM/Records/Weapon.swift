// WEAP record decoded into engine types: weapons and the unarmed pseudo-weapon.
// DATA holds the inventory numbers, DNAM the combat numbers. CRDT is 16 bytes
// classic and 24 in SSE, so its size picks the layout. INAM names the swing
// impact set and BIDS the shield-bash set. Layout: docs/skyrim/formats/item-records.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct Weapon: Sendable {
    /// DNAM animation type. Decides the attack animation set and, with the
    /// keywords, what the weapon reads as in the UI.
    public enum AnimationType: UInt8, Equatable, Sendable {
        case other = 0
        case oneHandSword = 1
        case oneHandDagger = 2
        case oneHandAxe = 3
        case oneHandMace = 4
        case twoHandSword = 5
        case twoHandAxe = 6
        case bow = 7
        case staff = 8
        case crossbow = 9
    }

    public struct Flags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt16

        public init(rawValue: UInt16) {
            self.rawValue = rawValue
        }

        /// The weapon cannot be disarmed and stays with its owner at death.
        public static let cannotDrop = Flags(rawValue: 0x0008)
        /// The weapon is part of its owner's body, such as a turret's gun: it stays at death.
        public static let embeddedWeapon = Flags(rawValue: 0x0020)
        /// The player cannot see or use the weapon.
        public static let nonPlayable = Flags(rawValue: 0x0080)
    }

    /// `DNAM` flags at `0x28`; the game keeps the low 16 bits.
    public struct MoreFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt16

        public init(rawValue: UInt16) {
            self.rawValue = rawValue
        }

        /// No NPC picks the weapon for itself.
        public static let playerOnly = MoreFlags(rawValue: 0x0001)
        /// An NPC's shots with it use up arrows (xEdit, `WEAP DNAM`). No vanilla weapon has it.
        public static let npcsUseAmmo = MoreFlags(rawValue: 0x0002)
        /// An NPC picking a combat weapon gives it a score of 0.
        public static let notUsedInNormalCombat = MoreFlags(rawValue: 0x0040)
        /// A hit with the weapon starts no hostility, crime, or fight.
        public static let nonHostile = MoreFlags(rawValue: 0x1000)
        public static let boundWeapon = MoreFlags(rawValue: 0x2000)
    }

    /// CRDT — critical-hit numbers plus the SPEL applied on a critical.
    public struct CriticalData: Equatable, Sendable {
        public let damage: UInt16
        /// Chance multiplier; the CK constrains it to 0...1.5.
        public let percentMultiplier: Float
        /// True when the critical effect only fires on a killing blow.
        let onDeath: Bool
        /// SPEL applied on a critical hit; nil when unset.
        public let effect: FormID?
    }

    public let formID: FormID
    public internal(set) var fields: InventoryItemFields
    /// DESC — flavour text, set on artifacts and enchanted uniques.
    public internal(set) var description: LString?
    /// DATA gold value and weight.
    public internal(set) var itemValue: ItemValue
    /// DATA base damage before skill, perk and enchantment scaling.
    public internal(set) var damage: UInt16
    /// DNAM animation type; nil when the byte is outside the documented set.
    public internal(set) var animationType: AnimationType?
    /// DNAM attack speed multiplier.
    public internal(set) var speed: Float
    /// DNAM reach multiplier.
    public internal(set) var reach: Float
    public internal(set) var flags: Flags
    /// DNAM governing skill as an actor-value index; nil outside the skills (6 to 23),
    /// as the game sets it at load.
    public internal(set) var skill: Int32?
    /// DNAM resist actor value; nil outside the resists (39 to 45), as the game sets it
    /// at load.
    public internal(set) var resist: Int32?
    /// DNAM stagger magnitude.
    public internal(set) var stagger: Float
    /// DNAM 0x24 On Hit: 0 rolls as usual, 1 dismember only, 2 explode only, 3 neither.
    public internal(set) var onHit: UInt32 = 0
    public internal(set) var moreFlags = MoreFlags()
    /// DNAM 0x34-0x3C: the Rumble tab's left and right motor strength and seconds.
    public internal(set) var rumble: Rumble
    public internal(set) var criticalData: CriticalData?
    /// EITM — ENCH applied by the weapon; nil on unenchanted weapons.
    public internal(set) var enchantment: FormID?
    /// EAMT — enchantment charge; feeds the gold-value formula.
    public internal(set) var enchantmentCharge: UInt16?
    /// ETYP — EQUP slot ("BothHands", "EitherHand").
    public internal(set) var equipType: FormID?
    /// CNAM — the WEAP this record templates from, nil when standalone.
    public let template: FormID?
    /// INAM — the IPDS an ordinary swing's impact resolves through; nil when
    /// the weapon names none.
    public internal(set) var impactDataSet: FormID?
    /// BIDS — the IPDS a shield bash resolves through; nil when unset. Not the
    /// swing's set: UESP names the two separately and only bashing reads this.
    public internal(set) var blockBashImpactDataSet: FormID?
    /// The fields no game system reads yet: sounds, scope, first-person model.
    public internal(set) var details: WeaponDetails

    /// The nodes a shooter with no AI process, such as a trap, launches this weapon's
    /// projectile from, in the order it looks for them (docs/skyrim/formats/item-records.md).
    public var launchNodeNames: [String] {
        if let node = embeddedNode {
            return [node, "##ProjectileNode"]
        }
        return ["ProjectileNode", "##ProjectileNode"]
    }

    /// The `NNAM` node of an embedded weapon (flag `0x20`); nil for any other weapon.
    public var embeddedNode: String? {
        guard flags.contains(.embeddedWeapon), let node = details.embeddedWeaponNode, !node.isEmpty
        else { return nil }
        return node
    }

    public let skipped: FieldTally

    /// The actor values the game keeps as a weapon's skill; any other becomes none.
    static let skillActorValues: ClosedRange<Int32> = 6 ... 23
    /// The actor values the game keeps as a weapon's resist; any other becomes none.
    static let resistActorValues: ClosedRange<Int32> = 39 ... 45

    public init(record: ESMRecord, localized: Bool) throws {
        var rest = try RecordFields(record: record, type: "WEAP", localized: localized)
        formID = rest.formID

        var fields = InventoryItemFields()
        var payload = WeaponFields()
        try rest.readEach { field in
            try fields.decode(field: field, localized: localized)
                || payload.decode(field: field, localized: localized)
        }
        details = WeaponDetails(&rest)
        skipped = rest.finish()
        self.fields = fields
        description = payload.description
        itemValue = payload.itemValue
        damage = payload.damage
        animationType = payload.animationType
        speed = payload.speed
        reach = payload.reach
        flags = payload.flags
        skill = payload.skill
        resist = payload.resist
        stagger = payload.stagger
        onHit = payload.onHit
        moreFlags = payload.moreFlags
        rumble = payload.rumble
        criticalData = payload.criticalData
        enchantment = payload.enchantment
        enchantmentCharge = payload.enchantmentCharge
        equipType = payload.equipType
        template = payload.template
        impactDataSet = payload.impactDataSet
        blockBashImpactDataSet = payload.blockBashImpactDataSet
    }

    /// Accumulator for the WEAP-specific subrecords; exists so the field
    /// switch and the three struct decoders each stay inside the strict-lint
    /// complexity and body-length caps.
    private struct WeaponFields {
        var description: LString?
        var itemValue = ItemValue.zero
        var damage: UInt16 = 0
        var animationType: AnimationType?
        var speed: Float = 0
        var reach: Float = 0
        var flags = Flags()
        var skill: Int32?
        var resist: Int32?
        var stagger: Float = 0
        var onHit: UInt32 = 0
        var moreFlags = MoreFlags()
        var rumble = Rumble(left: 0, right: 0, seconds: 0)
        var criticalData: CriticalData?
        var enchantment: FormID?
        var enchantmentCharge: UInt16?
        var equipType: FormID?
        var template: FormID?
        var impactDataSet: FormID?
        var blockBashImpactDataSet: FormID?

        mutating func decode(field: ESMField, localized: Bool) throws -> Bool {
            switch field.type {
            case "DESC":
                description = try LString(field: field, localized: localized)
            case "DATA":
                try decodeData(field)
            case "DNAM":
                try decodeWeaponData(field)
            case "CRDT":
                criticalData = try Weapon.decodeCritical(field)
            case "EITM":
                enchantment = try InventoryItemFields.optionalFormID(field)
            case "EAMT":
                guard field.data.count >= 2 else { break }
                var reader = BinaryReader(field.data)
                enchantmentCharge = try reader.readUInt16()
            case "ETYP":
                equipType = try InventoryItemFields.optionalFormID(field)
            case "CNAM":
                template = try InventoryItemFields.optionalFormID(field)
            case "INAM":
                impactDataSet = try InventoryItemFields.optionalFormID(field)
            case "BIDS":
                blockBashImpactDataSet = try InventoryItemFields.optionalFormID(field)
            default:
                return false
            }
            return true
        }

        /// DATA: uint32 value, float weight, uint16 damage.
        private mutating func decodeData(_ field: ESMField) throws {
            guard field.data.count >= 10 else {
                throw ESMError.malformed(
                    "WEAP DATA has \(field.data.count) bytes, expected 10"
                )
            }
            var reader = BinaryReader(field.data)
            itemValue = try ItemValue(
                value: Int32(bitPattern: reader.readUInt32()),
                weight: reader.readFloat32()
            )
            damage = try reader.readUInt16()
        }

        /// DNAM: 100 bytes; the engine reads offsets 0x00 to 0x0C, 0x24, 0x28, 0x34 to 0x3C,
        /// 0x4C, 0x58, and 0x60 and skips the rest.
        private mutating func decodeWeaponData(_ field: ESMField) throws {
            guard field.data.count >= 0x64 else {
                throw ESMError.malformed(
                    "WEAP DNAM has \(field.data.count) bytes, expected 100"
                )
            }
            var reader = BinaryReader(field.data)
            animationType = try AnimationType(rawValue: reader.readUInt8())
            reader.skip(3) // unused
            speed = try reader.readFloat32()
            reach = try reader.readFloat32()
            flags = try Flags(rawValue: reader.readUInt16())
            reader.seek(to: 0x24)
            onHit = try reader.readUInt32()
            moreFlags = try MoreFlags(rawValue: UInt16(truncatingIfNeeded: reader.readUInt32()))
            reader.seek(to: 0x34)
            rumble = try Rumble(
                left: reader.readFloat32(), right: reader.readFloat32(),
                seconds: reader.readFloat32()
            )
            reader.seek(to: 0x4C)
            let rawSkill = try Int32(bitPattern: reader.readUInt32())
            skill = Weapon.skillActorValues.contains(rawSkill) ? rawSkill : nil
            reader.seek(to: 0x58)
            let rawResist = try Int32(bitPattern: reader.readUInt32())
            resist = Weapon.resistActorValues.contains(rawResist) ? rawResist : nil
            reader.seek(to: 0x60)
            stagger = try reader.readFloat32()
        }
    }

    /// CRDT decode. The SPEL link sits at a different offset in SSE than in
    /// Skyrim classic, so the payload size — not the plugin's form version —
    /// picks the layout: an SSE-only engine still has to read mod records
    /// carried over from classic.
    private static func decodeCritical(_ field: ESMField) throws -> CriticalData? {
        let size = field.data.count
        guard size == 16 || size == 24 else { return nil }
        var reader = BinaryReader(field.data)
        let damage = try reader.readUInt16()
        reader.skip(2) // unused
        let percentMultiplier = try reader.readFloat32()
        let onDeath = try reader.readUInt8() != 0
        reader.seek(to: size == 24 ? 0x10 : 0x0C)
        let effect = try FormID(reader.readUInt32())
        return CriticalData(
            damage: damage,
            percentMultiplier: percentMultiplier,
            onDeath: onDeath,
            effect: effect.isNull ? nil : effect
        )
    }
}

/// WEAP fields beyond what combat reads. xEdit dev-4.1.6 names each one;
/// docs/skyrim/formats/item-records.md.
nonisolated public struct WeaponDetails: Equatable, Sendable {
    /// MOD3 group — the model shown while aiming through a scope.
    var scopeModel: ModelData?
    /// EFSD — the EFSH shown while scoped.
    let scopeEffect: FormID?
    /// NNAM — the node an embedded weapon attaches to.
    let embeddedWeaponNode: String?
    /// WNAM — the STAT whose model the player's weapon shows, in both views.
    public internal(set) var firstPersonModel: FormID?
    /// BAMT — the MATT a block hits instead of the weapon's own.
    public internal(set) var alternateBlockMaterial: FormID?
    /// SNAM — plays when the weapon launches its projectile.
    public internal(set) var fireSound: FormID?
    /// XNAM — the fire sound for the player in first person.
    public internal(set) var firstPersonFireSound: FormID?
    /// NAM7 — loops while the actor attacks without a pause.
    public internal(set) var attackLoopSound: FormID?
    /// TNAM — plays on each weapon-swing animation event.
    public internal(set) var swingSound: FormID?
    /// UNAM — loops while the weapon is equipped and its holder is alive.
    public internal(set) var equippedLoopSound: FormID?
    /// NAM9 — plays on the begin-draw animation event.
    public internal(set) var drawSound: FormID?
    /// NAM8 — plays on the begin-sheathe animation event.
    public internal(set) var sheatheSound: FormID?
    /// VNAM — detection sound level: 0 loud, 1 normal, 2 silent, 3 very loud.
    public let detectionSoundLevel: UInt32?
    var destructible: Destructible?

    init(_ fields: inout RecordFields) {
        scopeModel = fields.model(path: "MOD3", hashes: "MO3T", alternates: "MO3S")
        scopeEffect = fields.formID("EFSD")
        embeddedWeaponNode = fields.zstring("NNAM")
        firstPersonModel = fields.formID("WNAM")
        alternateBlockMaterial = fields.formID("BAMT")
        fireSound = fields.formID("SNAM")
        firstPersonFireSound = fields.formID("XNAM")
        attackLoopSound = fields.formID("NAM7")
        swingSound = fields.formID("TNAM")
        equippedLoopSound = fields.formID("UNAM")
        drawSound = fields.formID("NAM9")
        sheatheSound = fields.formID("NAM8")
        detectionSoundLevel = fields.uint32("VNAM")
        destructible = fields.destructible()
    }
}

nonisolated extension Weapon {
    public struct Rumble: Equatable, Sendable {
        public let left: Float
        public let right: Float
        public let seconds: Float

        init(left: Float, right: Float, seconds: Float) {
            self.left = left
            self.right = right
            self.seconds = seconds
        }
    }
}

nonisolated extension Weapon {
    /// This weapon after its `CNAM` template overwrites it, as the game does at load. The
    /// name, enchantment and its charge, value, and `NNAM` node stay this weapon's own
    /// (docs/skyrim/formats/item-records.md#weap).
    public func inheriting(from template: Weapon) -> Weapon {
        var weapon = self
        weapon.fields.modelPath = template.fields.modelPath
        weapon.fields.modelTextureHashes = template.fields.modelTextureHashes
        weapon.fields.modelAlternateTextures = template.fields.modelAlternateTextures
        weapon.fields.iconPath = template.fields.iconPath
        weapon.fields.messageIconPath = template.fields.messageIconPath
        weapon.fields.pickupSound = template.fields.pickupSound
        weapon.fields.dropSound = template.fields.dropSound
        weapon.fields.keywords = template.fields.keywords
        weapon.itemValue = ItemValue(value: itemValue.value, weight: template.itemValue.weight)
        weapon.damage = template.damage
        weapon.equipType = template.equipType
        weapon.description = template.description
        weapon.impactDataSet = template.impactDataSet
        weapon.blockBashImpactDataSet = template.blockBashImpactDataSet
        weapon.animationType = template.animationType
        weapon.speed = template.speed
        weapon.reach = template.reach
        weapon.flags = template.flags
        weapon.skill = template.skill
        weapon.resist = template.resist
        weapon.stagger = template.stagger
        weapon.onHit = template.onHit
        weapon.moreFlags = template.moreFlags
        weapon.rumble = template.rumble
        weapon.criticalData = template.criticalData
        weapon.details.inherit(from: template.details)
        return weapon
    }
}

nonisolated extension WeaponDetails {
    mutating func inherit(from template: WeaponDetails) {
        scopeModel = template.scopeModel
        firstPersonModel = template.firstPersonModel
        alternateBlockMaterial = template.alternateBlockMaterial
        destructible = template.destructible
        fireSound = template.fireSound
        firstPersonFireSound = template.firstPersonFireSound
        attackLoopSound = template.attackLoopSound
        swingSound = template.swingSound
        equippedLoopSound = template.equippedLoopSound
        drawSound = template.drawSound
        sheatheSound = template.sheatheSound
    }
}
