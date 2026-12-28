public import OpenSkyActorsInterface
public import OpenSkyFormatsESM
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// Everything a swing needs to know about the weapon making it.
nonisolated public struct MeleeWeaponProfile: Equatable, Sendable {
    /// WEAP DATA base damage.
    public private(set) var damage: Float
    /// WEAP DNAM `reach` multiplier.
    public let reach: Float
    /// WEAP DNAM `speed`, written to `weaponSpeedMult`.
    public let speed: Float
    /// WEAP DNAM `stagger` magnitude, written to `staggerMagnitude` on the
    /// target's graph.
    public private(set) var stagger: Float
    /// The WEAP itself, for the readout and the impact-data lookup. Nil for an
    /// unarmed swing.
    public let weapon: FormID?
    /// BIDS — the impact data set the hit resolves its sound through.
    public let impactDataSet: FormID?
    /// Which animation set the graph plays for this weapon, written to `iRightHandType`.
    public let handType: CombatHandType
    /// The weapon's resolved enchantment, or nil. Fixed at equip time, so a swing applies
    /// what the weapon had when it started.
    public let enchantment: ItemEnchantmentProfile?
    /// WEAP DATA carry weight, which sets a power attack's stamina cost.
    public let weight: Float
    /// WEAP flags-2 `0x1000`: a struck actor does not react to the hit with hostility,
    /// a crime, or a fight (docs/skyrim/formats/item-records.md#weap).
    public var isNonHostile = false
    /// WEAP `BIDS`: the impact set a bash with this weapon plays, when no shield's applies
    /// (docs/skyrim/combat/melee.md#impact-sound).
    public var bashImpactDataSet: FormID?
    /// WEAP `BAMT`: the material a blow blocked with this weapon strikes
    /// (docs/skyrim/formats/footstep.md#ipds).
    public var blockMaterial: FormID?
    /// What this copy's tempering adds to the record's damage.
    public private(set) var tempering: Float = 0
    /// False for a blow that hurts nobody, whatever its attacker's perks and values add.
    public private(set) var dealsDamage = true

    public init(
        damage: Float,
        reach: Float,
        speed: Float = 1,
        stagger: Float = 0,
        weapon: FormID? = nil,
        impactDataSet: FormID? = nil,
        handType: CombatHandType = .handToHand,
        enchantment: ItemEnchantmentProfile? = nil,
        weight: Float = 0
    ) {
        self.damage = damage
        self.reach = reach
        self.speed = speed
        self.stagger = stagger
        self.weapon = weapon
        self.impactDataSet = impactDataSet
        self.handType = handType
        self.enchantment = enchantment
        self.weight = weight
    }

    /// The profile of a bare-handed swing on a session with no unarmed WEAP
    /// record. One point of damage and a reach multiplier of 1, so the swing
    /// reaches exactly `fCombatDistance`.
    public static let unarmed = MeleeWeaponProfile(damage: 1, reach: 1)

    /// A hand holding a readied spell. It only carries `CombatHandType.spell` into
    /// `iRightHandType` for `magicbehavior.hkx`; that hand's button goes to the cast loop.
    public static let readiedSpell = MeleeWeaponProfile(damage: 1, reach: 1, handType: .spell)

    /// This profile with the tempering bonus of a copy at `level` added.
    public func tempered(level: Int32) -> MeleeWeaponProfile {
        var profile = self
        profile.tempering += Tempering.bonus(level: level, isBodyArmor: false)
        return profile
    }

    /// The weight a power attack pays for: 1 in a hand without a weapon.
    var staminaWeight: Float {
        switch handType {
        case .handToHand, .spell: 1
        default: weight
        }
    }

    public var temperedDamage: Float {
        damage + tempering
    }

    /// A blow that hurts and staggers nobody.
    public var harmless: MeleeWeaponProfile {
        var profile = self
        profile.damage = 0
        profile.tempering = 0
        profile.stagger = 0
        profile.dealsDamage = false
        return profile
    }

    /// One decoded WEAP as a swing profile.
    public init(weapon record: Weapon, enchantment: ItemEnchantmentProfile? = nil) {
        self.init(
            damage: Float(record.damage),
            reach: record.reach.isFinite && record.reach > 0 ? record.reach : 1,
            speed: record.speed.isFinite && record.speed > 0 ? record.speed : 1,
            stagger: record.stagger.isFinite ? max(0, record.stagger) : 0,
            weapon: record.formID,
            impactDataSet: record.impactDataSet,
            handType: CombatHandType(weapon: record.animationType),
            enchantment: enchantment,
            weight: record.itemValue.weight.isFinite ? max(0, record.itemValue.weight) : 0
        )
        isNonHostile = record.moreFlags.contains(.nonHostile)
        bashImpactDataSet = record.blockBashImpactDataSet
        blockMaterial = record.details.alternateBlockMaterial
    }
}
