// The combat decisions as pure functions: what the player holds, which arrow
// a shot takes, which spells an actor may cast. `CombatCoordinator` is the
// shell that reads the world. See docs/opensky/core/coordinators.md.

public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyProgressionInterface

/// One item the player wears, as the hand rules see it.
nonisolated public enum CombatWornItem: Equatable, Sendable {
    case weapon(MeleeWeaponProfile)
    /// A one-handed weapon equipped into the left hand.
    case leftWeapon(MeleeWeaponProfile)
    case shield
    case torch
    case other
}

/// Which of the player's hands hold a readied spell.
nonisolated public struct ReadiedHands: Equatable, Sendable {
    public var right: Bool
    public var left: Bool

    static let none = ReadiedHands(right: false, left: false)
}

/// Both hands as the behavior graph counts them.
nonisolated public struct CombatHands: Equatable, Sendable {
    public let weapon: MeleeWeaponProfile
    public let offHand: CombatHandType
    /// The left hand's melee weapon, which then attacks instead of blocking.
    public let leftWeapon: MeleeWeaponProfile?

    public init(
        weapon: MeleeWeaponProfile, offHand: CombatHandType, leftWeapon: MeleeWeaponProfile? = nil
    ) {
        self.weapon = weapon
        self.offHand = offHand
        self.leftWeapon = leftWeapon
    }
}

/// One known spell with the facts the combat gates read.
nonisolated public struct CombatSpellCandidate: Equatable, Sendable {
    public let option: CombatSpellOption
    /// False for an ability or a power.
    public let isSpell: Bool
    public let targetsSelf: Bool
    /// The cast loop carries out its delivery.
    public let isDeliverable: Bool
    /// At least one effect entry is flagged hostile.
    public let isHostile: Bool
    /// Its ETYP lets the cast hand ready it.
    public let fitsHand: Bool
    /// An effect raises the target's Health: a restore or a heal over time.
    public let restoresHealth: Bool

    public init(
        option: CombatSpellOption,
        isSpell: Bool,
        targetsSelf: Bool,
        isDeliverable: Bool,
        isHostile: Bool,
        fitsHand: Bool,
        restoresHealth: Bool = false
    ) {
        self.option = option
        self.isSpell = isSpell
        self.targetsSelf = targetsSelf
        self.isDeliverable = isDeliverable
        self.isHostile = isHostile
        self.fitsHand = fitsHand
        self.restoresHealth = restoresHealth
    }
}

/// The combat rules over plain values. It reads no world state.
nonisolated public enum CombatCore {
    /// `Mod Percent Blocked` (39): Shield Wall.
    static let percentBlockedEntryPoint = PerkEntryPoint.modPercentBlocked

    /// A readied spell wins, because readying it unequipped that hand. A
    /// two-handed weapon fills both hands, a second weapon is the off-hand one,
    /// and a shield is slot 39. A weapon in the left hand wins over a shield or a torch.
    public static func hands(worn: [CombatWornItem], readied: ReadiedHands) -> CombatHands {
        let held = wornHands(worn)
        let weapon = readied.right ? MeleeWeaponProfile.readiedSpell : held.weapon
        let offHand = readied.left ? CombatHandType.spell : held.offHand
        // An empty left hand punches unless the right one can block with its weapon.
        let punches = offHand == .handToHand && !weapon.handType.isOneHandedMelee
        return CombatHands(
            weapon: weapon,
            offHand: offHand,
            leftWeapon: readied.left ? nil : held.leftWeapon ?? (punches ? .unarmed : nil)
        )
    }

    /// What an equipped item that is no weapon counts as. A torch is a `LIGH` that takes
    /// the left hand.
    static func wornItem(_ occupancy: EquipmentOccupancy, isLight: Bool) -> CombatWornItem {
        if occupancy.slots.contains(.shield) {
            return .shield
        }
        return isLight && occupancy.hands.contains(.leftHand) ? .torch : .other
    }

    private static func wornHands(_ worn: [CombatWornItem]) -> CombatHands {
        let weapons = worn.compactMap { item -> MeleeWeaponProfile? in
            guard case let .weapon(profile) = item else { return nil }
            return profile
        }
        let emptyOffHand: CombatHandType = if worn.contains(.shield) {
            .shield
        } else {
            worn.contains(.torch) ? .torch : .handToHand
        }
        let left = worn.lazy.compactMap { item -> MeleeWeaponProfile? in
            guard case let .leftWeapon(profile) = item else { return nil }
            return profile
        }.first
        if let left {
            let right = weapons.first { !$0.handType.occupiesBothHands } ?? .unarmed
            // A staff in the left hand casts, so no swing uses it.
            return CombatHands(
                weapon: right, offHand: left.handType,
                leftWeapon: left.handType == .staff ? nil : left
            )
        }
        guard let right = weapons.first else {
            return CombatHands(weapon: .unarmed, offHand: emptyOffHand)
        }
        if right.handType.occupiesBothHands {
            return CombatHands(weapon: right, offHand: right.handType)
        }
        if weapons.count > 1 {
            let second = weapons[1]
            return CombatHands(
                weapon: right, offHand: second.handType,
                leftWeapon: second.handType.isOneHandedMelee ? second : nil
            )
        }
        return CombatHands(weapon: right, offHand: emptyOffHand)
    }

    /// The first worn bow or crossbow.
    public static func bow(worn: [CombatWornItem]) -> MeleeWeaponProfile {
        for case let .weapon(profile) in worn
            where profile.handType == .bow || profile.handType == .crossbow
        {
            return profile
        }
        return .unarmed
    }

    /// A hand holding a readied spell gives its button to the cast loop.
    /// A staff casts instead of swinging, so its hand's button goes to the caster.
    /// While a shot is nocked or drawn, block zooms the bow and raises no guard.
    public static func meleeIntent(
        _ intent: MeleeIntent, readied: ReadiedHands, staffInRight: Bool = false,
        staffInLeft: Bool = false, bowAiming: Bool = false, leftArmed: Bool = false
    ) -> MeleeIntent {
        var masked = intent
        if leftArmed {
            masked.leftAttackHeld = masked.block
            masked.block = false
        }
        if bowAiming {
            masked.block = false
        }
        if readied.right || staffInRight {
            masked.attack = false
            masked.attackHeld = false
        }
        if readied.left || staffInLeft {
            masked.block = false
        }
        return masked
    }

    /// The equipped arrow, else the first carried arrow that flies in stable stack order.
    /// `bolts` asks for crossbow bolts instead of arrows.
    static func arrow(
        equipped: [FormID] = [],
        carried: [FormID],
        bolts: Bool = false,
        resolve: (FormID) -> ArcheryAmmunition?
    ) -> ArcheryAmmunition? {
        for item in equipped + carried {
            if let arrow = resolve(item), arrow.isBolt == bolts {
                return arrow
            }
        }
        return nil
    }

    /// Health as a fraction in 0...1. Full when the maximum is not positive.
    static func healthFraction(current: Float, maximum: Float) -> Float {
        guard maximum > 0 else { return 1 }
        return min(1, max(0, current / maximum))
    }

    /// Nil unless the spell is a hostile, deliverable, hand-cast spell aimed
    /// at someone else (docs/skyrim/ai/ai-spell-use.md).
    static func spellOption(_ candidate: CombatSpellCandidate) -> CombatSpellOption? {
        guard
            candidate.isSpell,
            !candidate.targetsSelf,
            candidate.isDeliverable,
            candidate.isHostile,
            candidate.fitsHand
        else { return nil }
        return candidate.option
    }

    /// Nil unless the spell is a deliverable, hand-cast heal the caster aims at itself
    /// (docs/skyrim/combat/behavior.md#game-settings).
    static func healOption(_ candidate: CombatSpellCandidate) -> CombatSpellOption? {
        guard
            candidate.isSpell,
            candidate.targetsSelf,
            candidate.isDeliverable,
            !candidate.isHostile,
            candidate.restoresHealth,
            candidate.fitsHand
        else { return nil }
        var option = candidate.option
        option.purpose = .heal
        return option
    }

    static func castingProfile(_ facts: CombatCastingFacts) -> CombatCastingProfile {
        CombatCastingProfile(
            magicka: facts.magicka,
            options: facts.spells.compactMap(spellOption).sorted { $0.spell < $1.spell },
            heals: facts.spells.compactMap(healOption).sorted { $0.spell < $1.spell },
            shouts: facts.shouts.sorted { $0.spell < $1.spell }
        )
    }

    /// The player answers from its melee guard, with its shield's base rating when it
    /// holds one. Every other actor answers from its combat behavior machine.
    public static func block(
        of target: ReferenceKey,
        playerIsBlocking: Bool,
        playerShieldRating: Float? = nil,
        machineBlock: MeleeBlockKind?
    ) -> MeleeBlockKind? {
        guard target == .player else { return machineBlock }
        guard playerIsBlocking else { return nil }
        return playerShieldRating.map { .shield(baseArmorRating: $0) } ?? .weapon
    }
}
