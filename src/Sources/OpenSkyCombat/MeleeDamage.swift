// How much health a landed swing takes off, and what a block leaves of it.
// Every result is a fraction in `0...1`; the readout multiplies by 100.
// The blocker's and the attacker's bonus terms stay separate, because they act
// on opposite sides of the hit. Documented in docs/skyrim/combat/melee-damage.md.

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

    /// What one landed swing takes off the target's health. `block` is nil when the
    /// target was not blocking. `bonusMultiplier` is the blocker's
    /// `CombatFortifyBonus.block`.
    static func resolve(
        weapon: MeleeWeaponProfile,
        block: MeleeBlockKind?,
        settings: CombatSettings,
        blockSkill: Float = defaultBlockSkill,
        isPowerAttack: Bool = false,
        bonusMultiplier: Float = 1,
        strike: WeaponStrike = .plain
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
            attackerDamage: base,
            block: block,
            settings: settings,
            blockSkill: blockSkill,
            isPowerAttack: isPowerAttack,
            bonusMultiplier: bonusMultiplier
        )
        return MeleeDamageResult(
            base: base, incoming: incoming, blockedFraction: fraction,
            applied: passed * (1 - fraction), strike: strike, block: block
        )
    }

    /// The blocked fraction on its own, capped at `fBlockMax`.
    static func blockedFraction(
        attackerDamage: Float,
        block: MeleeBlockKind,
        settings: CombatSettings,
        blockSkill: Float = defaultBlockSkill,
        isPowerAttack: Bool = false,
        bonusMultiplier: Float = 1
    ) -> Float {
        let skill = blockSkill.isFinite ? max(0, blockSkill) : 0
        let skillTerm = 1 + skill * settings.blockSkillMult.value / 100
        let branch: Float = switch block {
        case .weapon:
            (settings.blockWeaponBase.value
                + settings.blockWeaponScaling.value * max(0, attackerDamage) * skillTerm / 100)
                * settings.blockAmountWeaponMult.value
        case let .shield(rating):
            settings.shieldBaseFactor.value
                + settings.shieldScalingFactor.value
                * (rating.isFinite ? max(0, rating) : 0) * skillTerm / 100
        }
        let bonus = bonusMultiplier.isFinite ? max(0, bonusMultiplier) : 1
        let power = isPowerAttack ? settings.blockPowerAttackMult.value : 1
        let raw = branch * bonus * power
        let cap = settings.blockMax.value.isFinite ? max(0, settings.blockMax.value) : 0
        guard raw.isFinite else { return 0 }
        return min(max(raw, 0), cap)
    }
}
