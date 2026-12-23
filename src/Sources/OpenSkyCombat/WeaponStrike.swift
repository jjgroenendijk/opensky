// The terms a weapon hit is scaled by beyond its base damage and the block:
// the attacker's weapon skill, a sneak attack, the target's worn armour, and the
// perks of both sides. Sources and the order of the terms: docs/skyrim/combat/melee-damage.md.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// The scale terms of one hit. `plain` changes nothing.
nonisolated public struct WeaponStrike: Equatable, Sendable {
    public var skillMultiplier: Float
    /// 1 unless the target did not detect the attacker.
    public var sneakMultiplier: Float
    /// The fraction of damage the target's armour stops, after the cap.
    public var armorFraction: Float
    /// The share the target's value of the weapon's `DNAM` resist stops, after armour.
    var weaponResistFraction: Float = 0
    /// `1 + fPowerAttackDefaultBonus` for a power attack.
    var powerMultiplier: Float = 1
    /// `Mod Attack Damage` of the attacker times `Mod Incoming Damage` of the target.
    var perkMultiplier: Float = 1
    /// The attacker's `Attack Damage Mult` actor value, which scales weapons, fists, and bashes.
    public var attackDamageMultiplier: Float = 1
    /// The attack's `ATKD` damage multiplier (docs/skyrim/combat/attack-data.md).
    public var attackDataMultiplier: Float = 1
    /// What `Calculate Weapon Damage` adds to the base damage.
    public var weaponDamageBonus: Float = 0
    /// The critical damage, added after every factor. Tempering does not raise it.
    public var criticalDamage: Float = 0
    /// An unarmed critical adds the base damage times this share instead.
    public var criticalBaseShare: Float = 0
    var isCritical = false
    /// `Mod Target Stagger` of the attacker times `Mod Incoming Stagger` of the target.
    var staggerMultiplier: Float = 1
    /// `Mod Bashing Damage`, which scales a bash.
    var bashMultiplier: Float = 1

    public static let plain = Self()

    public init(
        skillMultiplier: Float = 1,
        sneakMultiplier: Float = 1,
        armorFraction: Float = 0
    ) {
        self.skillMultiplier = skillMultiplier
        self.sneakMultiplier = sneakMultiplier
        self.armorFraction = armorFraction
    }

    var isSneakAttack: Bool {
        sneakMultiplier != 1
    }

    /// Every term as one factor on the damage.
    public var factor: Float {
        let terms = [
            skillMultiplier, sneakMultiplier, 1 - armorFraction, 1 - weaponResistFraction,
            powerMultiplier, perkMultiplier, attackDamageMultiplier, attackDataMultiplier
        ]
        return terms.reduce(1) { $0 * ($1.isFinite ? max(0, $1) : 1) }
    }

    /// The damage of a blow with `base` damage, before the block.
    public func damage(base: Float, attack: Float = 1) -> Float {
        let bonus = weaponDamageBonus.isFinite ? weaponDamageBonus : 0
        let critical = criticalDamage.isFinite ? max(0, criticalDamage) : 0
        let share = criticalBaseShare.isFinite ? max(0, criticalBaseShare) : 0
        return max(0, base + bonus) * attack * factor + critical + max(0, base) * share
    }
}

/// Who strikes with what. The perk terms of a hit read it.
nonisolated public struct CombatBlow: Equatable, Sendable {
    public var attacker: ReferenceKey
    /// The WEAP, nil for an unarmed blow.
    public var weapon: FormID?
    public var handType: CombatHandType
    public var kind: MeleeStrikeKind
    /// The base damage `Calculate Weapon Damage` starts from.
    public var baseDamage: Float
    /// The `ATKE` event an NPC's attack pick chose, in place of the kind's own.
    public var attackEvent: String?
    /// The hand whose weapon strikes.
    public var hand = MeleeStrikeHand.right

    public init(
        attacker: ReferenceKey,
        weapon: FormID? = nil,
        handType: CombatHandType,
        kind: MeleeStrikeKind = .normal,
        baseDamage: Float = 0
    ) {
        self.attacker = attacker
        self.weapon = weapon
        self.handType = handType
        self.kind = kind
        self.baseDamage = baseDamage
    }
}

/// One worn piece, with its tempering already added to the rating.
nonisolated struct WornArmorPiece: Equatable, Sendable {
    let rating: Float
    let type: ArmorType
}

/// The armour skills of the wearer, 0 through 100.
nonisolated struct ArmorSkills: Equatable, Sendable {
    var light: Float
    var heavy: Float
}

nonisolated enum WeaponStrikeRules: Sendable {
    /// The player's damage factor for `skill`: 1 at 0, `fDamagePCSkillMax` at 100.
    static func playerSkillMultiplier(
        skill: Float,
        settings: WeaponDamageSettings
    ) -> Float {
        1 + (settings.playerSkillMax - 1) * clampedSkill(skill) / 100
    }

    /// An NPC's damage factor for `skill`: `fDamageSkillMin` at 0, `fDamageSkillMax` at 100.
    static func npcSkillMultiplier(skill: Float, settings: WeaponDamageSettings) -> Float {
        settings.npcSkillMin
            + (settings.npcSkillMax - settings.npcSkillMin) * clampedSkill(skill) / 100
    }

    /// The sneak-attack factor of a weapon family, before perks. A bow has no
    /// setting and stays at 2 (UESP "Skyrim:Sneak").
    static func sneakMultiplier(
        handType: CombatHandType, settings: WeaponDamageSettings
    ) -> Float {
        let family: Float = switch handType {
        case .sword: settings.sneakOneHandedSword
        case .axe: settings.sneakOneHandedAxe
        case .mace: settings.sneakOneHandedMace
        case .dagger: settings.sneakDagger
        case .greatsword: settings.sneakTwoHandedSword
        case .battleaxe: settings.sneakTwoHandedAxe
        case .handToHand: settings.sneakHand
        case .bow, .crossbow: 2
        default: 1
        }
        return family * settings.sneakAttackMult * settings.sneakAttackBonusPercent / 100
    }

    /// The summed rating of the worn pieces, each scaled by its armour skill.
    /// `extra` is the `Damage Resist` actor value, which spells such as Oakflesh raise.
    static func armorRating(
        pieces: [WornArmorPiece],
        skills: ArmorSkills,
        isPlayer: Bool,
        extra: Float = 0,
        settings: WeaponDamageSettings
    ) -> Float {
        let top = isPlayer ? settings.armorRatingPlayerMax : settings.armorRatingMax
        let worn = pieces.reduce(Float(0)) { total, piece in
            let rating = piece.rating.isFinite ? max(0, piece.rating) : 0
            let factor: Float = switch piece.type {
            case .light:
                settings.armorRatingBase
                    + (top - settings.armorRatingBase) * clampedSkill(skills.light) / 100
            case .heavy:
                settings.armorRatingBase
                    + (top - settings.armorRatingBase) * clampedSkill(skills.heavy) / 100
            case .clothing:
                settings.clothingArmorScale
            }
            return total + rating * factor
        }
        return worn + (extra.isFinite ? extra : 0)
    }

    /// The stopped fraction: rating times `fArmorScalingFactor` percent, plus
    /// `fArmorBaseFactor` per light or heavy piece, capped at `fMaxArmorRating`.
    static func armorFraction(
        rating: Float, pieces: [WornArmorPiece], settings: WeaponDamageSettings
    ) -> Float {
        let armored = pieces.count { $0.type != .clothing }
        let raw = max(0, rating) * settings.armorScalingFactor / 100
            + Float(armored) * settings.armorBaseFactor
        let cap = max(0, settings.maxArmorRating) / 100
        guard raw.isFinite else { return 0 }
        return min(max(raw, 0), cap)
    }

    /// The target's value of a weapon's resist, capped at 100, as a share. Zero or less
    /// stops nothing (docs/skyrim/formats/item-records.md#weap).
    static func weaponResistFraction(targetValue: Float) -> Float {
        guard targetValue.isFinite, targetValue > 0 else { return 0 }
        return min(targetValue, 100) / 100
    }

    private static func clampedSkill(_ skill: Float) -> Float {
        skill.isFinite ? min(max(skill, 0), 100) : 0
    }
}
