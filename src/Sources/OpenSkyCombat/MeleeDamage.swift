// How much health a landed swing takes off, and what a block leaves of it.
// Every result is a fraction in `0...1`; the readout multiplies by 100.
// Documented in docs/skyrim/combat/melee-damage.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyPhysics

/// What the blocker was holding, which picks the formula branch.
nonisolated public enum MeleeBlockKind: Equatable, Sendable {
    /// Blocking with a weapon or a torch: scales on the *attacker's* base
    /// weapon damage.
    case weapon
    /// Blocking with a shield: scales on the shield's own base armour rating.
    case shield(baseArmorRating: Float)
}

/// The actor values of the blocker that the block formula reads.
nonisolated public struct MeleeBlocker: Equatable, Sendable {
    public var skill: Float
    /// The `ShieldPerks` actor value, which only a shield uses.
    public var shieldPerks: Float

    public init(skill: Float = MeleeDamage.defaultBlockSkill, shieldPerks: Float = 0) {
        self.skill = skill
        self.shieldPerks = shieldPerks
    }
}

/// One resolved hit's damage accounting, kept whole so a readout can explain a
/// number rather than just show it.
nonisolated public struct MeleeDamageResult: Equatable, Sendable {
    /// The damage of the weapon's record.
    public let base: Float
    /// The damage before armour.
    public let incoming: Float
    /// The fraction the block absorbed, after the cap. Zero when unblocked.
    let blockedFraction: Float
    /// What actually comes off health.
    let applied: Float
    /// The sneak attack, critical hit, and armour terms.
    public let strike: WeaponStrike
    /// What the target blocked with, or nil when it did not block.
    let block: MeleeBlockKind?

    init(
        base: Float,
        incoming: Float? = nil,
        blockedFraction: Float,
        applied: Float,
        strike: WeaponStrike = .plain,
        block: MeleeBlockKind? = nil
    ) {
        self.base = base
        self.incoming = incoming ?? base
        self.blockedFraction = blockedFraction
        self.applied = applied
        self.strike = strike
        self.block = block
    }

    var wasBlocked: Bool {
        blockedFraction > 0
    }
}

nonisolated public enum MeleeDamage: Sendable {
    /// The Block skill assumed for a character with no skill table: 15, the starting value
    /// for a race with no Block bonus (UESP "Skyrim:Block").
    public static let defaultBlockSkill: Float = 15

    /// What one landed swing takes off the target's health. `block` is nil when the hit
    /// cannot be blocked. `perks` applies the blocker's perks to the blocked share.
    static func resolve(
        weapon: MeleeWeaponProfile,
        block: MeleeBlockKind?,
        settings: CombatSettings,
        blocker: MeleeBlocker = MeleeBlocker(),
        isPowerAttack: Bool = false,
        isBareHanded: Bool = false,
        strike: WeaponStrike = .plain,
        perks: (Float) -> Float = { $0 }
    ) -> MeleeDamageResult {
        let base = weapon.damage.isFinite ? max(0, weapon.damage) : 0
        let tempered = weapon.temperedDamage
        let incoming = strike.damage ?? (tempered.isFinite ? max(0, tempered) : 0)
        let passed = strike.afterArmour(incoming)
        guard let block else {
            return MeleeDamageResult(
                base: base, incoming: incoming, blockedFraction: 0, applied: passed,
                strike: strike
            )
        }
        let fraction = blockedFraction(
            attackerDamage: isBareHanded ? 0 : base,
            block: block,
            settings: settings,
            blocker: blocker,
            isPowerAttack: isPowerAttack,
            perks: perks
        )
        return MeleeDamageResult(
            base: base, incoming: incoming, blockedFraction: fraction,
            applied: passed * (1 - fraction), strike: strike, block: block
        )
    }

    /// The blocked fraction on its own, after the perks and the cap.
    static func blockedFraction(
        attackerDamage: Float,
        block: MeleeBlockKind,
        settings: CombatSettings,
        blocker: MeleeBlocker = MeleeBlocker(),
        isPowerAttack: Bool = false,
        perks: (Float) -> Float = { $0 }
    ) -> Float {
        let base = settings.armorRatingBase.value
        let skill = base + (settings.armorRatingMax.value - base) * finite(blocker.skill) / 100
        let raw: Float = switch block {
        case .weapon:
            skill * finite(attackerDamage) * settings.blockWeaponScaling.value / 100
                + settings.blockWeaponBase.value
        case let .shield(rating):
            (skill + finite(blocker.shieldPerks)) * finite(rating)
                * settings.shieldScalingFactor.value / 100 + settings.shieldBaseFactor.value
        }
        let power = isPowerAttack ? settings.blockPowerAttackMult.value : 1
        return min(finite(perks(raw * power)), finite(settings.maxResistance.value) / 100)
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 0
    }
}
