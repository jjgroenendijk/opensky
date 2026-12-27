// What one landed swing does beyond its damage number: the block stamina, the skill
// uses, the hit spell, poison and enchantment, the script event, the stagger, and the
// impact. See docs/skyrim/combat/melee.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd

/// Part of `MeleeCombatRuntime`: one blow's effects on its target, in a fixed order.
@MainActor
struct MeleeBlowLanding {
    let world: any MeleeCombatWorld
    let weapon: MeleeWeaponProfile
    let kind: MeleeStrikeKind
    let skillUses: MeleeSkillUseSettings
    let staggers: StaggerSettings
    let impacts: MeleeImpactResolver?

    /// Returns whether the target staggered. `random` is drawn from only for the
    /// `iStaggerAttackChance` roll.
    func land(
        _ hit: MeleeHit, damage: MeleeDamageResult, random: inout ConditionRandom
    ) -> Bool {
        // Before the damage, because only a hit on a living actor counts.
        world.reportMeleeStrike(damage.strike, blow: blow, on: hit.target)
        let landed = world.applyMeleeDamage(damage.applied, to: hit.target, at: hit.position)
        if damage.wasBlocked {
            world.applyBlockStamina(damage, to: hit.target)
        }
        noteSkillUse(hit, damage: damage, landed: landed)
        if landed {
            world.applyMeleeHitSpell(blow, on: hit.target)
        }
        applyWeaponRiders(on: hit.target, landed: landed, blocked: damage.wasBlocked)
        applyEnchantment(hit)
        // After the damage, so an `OnHit` script sees the new health. `abHitBlocked`
        // comes from the damage formula's block term.
        var event = ScriptHitEvent(
            target: hit.target,
            aggressor: world.meleeAttacker.key,
            source: weapon.weapon,
            isPowerAttack: kind.isPowerAttack,
            isSneakAttack: damage.strike.isSneakAttack,
            isBashAttack: kind.isBash,
            isBlocked: damage.wasBlocked,
            damage: landed ? damage.applied : 0
        )
        event.isNonHostile = weapon.isNonHostile
        world.reportScriptHit(event)
        let staggered = stagger(
            hit.target, damage: damage, landed: landed, random: &random
        )
        // A swing only strikes actors; the race's impact material picks the entry.
        let swing = MeleeImpactChoice.dataSet(
            weapon: (weapon.weapon, weapon.impactDataSet),
            raceSet: world.unarmedImpactDataSet(of: world.meleeAttacker.key),
            blocked: damage.wasBlocked
        )
        let dataSet = kind.isBash
            ? MeleeImpactChoice.bashDataSet(
                shield: world.meleeShieldBashImpactDataSet(), weapon: weapon.bashImpactDataSet,
                swing: swing
            )
            : swing
        let race = world.impactMaterial(of: hit.target)
        // A blocked blow strikes the blocker's gear; a weapon without `BAMT` plays nothing.
        let material = damage.wasBlocked
            ? MeleeImpactChoice.blockedMaterial(world.meleeBlockGear(of: hit.target), race: race)
            : race
        if damage.wasBlocked, material == nil { return staggered }
        var impact = damage.wasBlocked
            ? dataSet.flatMap { impacts?.resolve(dataSet: $0, material: material) }
            : impacts?.resolveHit(dataSet: dataSet, material: material)
        let normalHit = !kind.isBash && !damage.wasBlocked
        if normalHit, world.meleeAttacker.key == .player, let resolved = impact {
            impact = resolved.playedByThePlayer()
        }
        impact?.target = hit.target
        impact?.attacker = world.meleeAttacker.key
        if let impact {
            world.playMeleeImpact(impact, at: hit.position)
        }
        return staggered
    }

    // MARK: - Private

    /// The swing, as the perk terms read it.
    private var blow: CombatBlow {
        CombatBlow(
            attacker: world.meleeAttacker.key,
            weapon: weapon.weapon,
            handType: weapon.handType,
            kind: kind,
            baseDamage: weapon.damage
        )
    }

    /// Reports what this blow taught both characters (`MeleeSkillUses`).
    private func noteSkillUse(_ hit: MeleeHit, damage: MeleeDamageResult, landed: Bool) {
        let blow = MeleeSkillUseBlow(
            attacker: world.meleeAttacker.key,
            target: hit.target,
            handType: weapon.handType,
            kind: kind,
            damage: damage,
            landed: landed,
            bashedWithShield: kind.isBash && world.meleeBashSource().shieldRating != nil,
            weapon: world.meleeResolvedWeapon(weapon.weapon)
        )
        for use in MeleeSkillUses.events(for: blow, settings: skillUses) {
            world.reportSkillUse(use)
        }
    }

    /// Fires the weapon's enchantment at the contact point. Only a contact
    /// enchantment fires. The world seam owns the charge, so a dry weapon returns a
    /// report that says so.
    private func applyEnchantment(_ hit: MeleeHit) {
        guard let profile = weapon.enchantment, profile.isContact else { return }
        _ = world.applyWeaponEnchantment(WeaponEnchantmentHit(
            profile: profile,
            attacker: world.meleeAttacker.key,
            struck: hit.target,
            at: hit.position,
            candidates: world.meleeTargets()
        ))
    }

    /// A landed hit carries any Enhance Weapon enchantment. The poison goes on a landed or
    /// a blocked swing, but never on a bash (docs/skyrim/items/inventory-equipment.md).
    private func applyWeaponRiders(on target: ReferenceKey, landed: Bool, blocked: Bool) {
        if landed || blocked, !kind.isBash {
            world.applyWeaponPoison(WeaponPoisonHit(
                attacker: world.meleeAttacker.key, weapon: weapon.weapon, target: target
            ))
        }
        if landed, weapon.weapon != nil {
            world.applyWeaponEnhancement(attacker: world.meleeAttacker.key, target: target)
        }
    }

    /// The reactions `HitReactionRule` gives this hit. The stagger comes before the Block
    /// Hit, and the attacker's recoil last.
    private func stagger(
        _ target: ReferenceKey, damage: MeleeDamageResult, landed: Bool,
        random: inout ConditionRandom
    ) -> Bool {
        guard damage.applied > 0 || damage.wasBlocked else { return false }
        var hit = reactionHit(on: target, damage: damage)
        hit.dealsDamage = landed && damage.applied > 0
        let reaction = HitReactionRule.reaction(hit, roll: random.percent(), settings: staggers)
        world.noteHitReaction(HitReactionReport(
            attacker: world.meleeAttacker.key, target: target, hit: hit, reaction: reaction
        ))
        let staggered = raiseStagger(reaction, direction: hit.facts.direction, on: target)
        if reaction.blockHit {
            _ = world.raiseCombatEvent(CombatGraphNames.blockHitStart, on: target)
        }
        if reaction.attackerRecoils {
            _ = world.raiseCombatEvent(CombatGraphNames.recoilStart, on: nil)
        }
        return staggered
    }

    /// Raises the large recoil or the stagger. The two stagger variables are written
    /// before the event, so the stagger behaviour reads this hit's values.
    private func raiseStagger(
        _ reaction: HitReaction, direction: Float, on target: ReferenceKey
    ) -> Bool {
        if reaction.largeRecoil {
            return world.raiseCombatEvent(CombatGraphNames.recoilLargeStart, on: target)
        }
        guard let magnitude = reaction.staggerMagnitude else { return false }
        world.writeCombatVariable(
            .real(magnitude), named: CombatGraphNames.staggerMagnitude, on: target
        )
        world.writeCombatVariable(
            .real(direction), named: CombatGraphNames.staggerDirection, on: target
        )
        return world.raiseCombatEvent(CombatGraphNames.staggerStart, on: target)
    }

    private func reactionHit(on target: ReferenceKey, damage: MeleeDamageResult) -> HitReactionHit {
        var hit = HitReactionHit()
        hit.facts = world.meleeHitFacts(
            on: target, event: kind.attackEvent, weaponStagger: weapon.stagger
        )
        hit.handType = weapon.handType
        hit.isBash = kind.isBash
        hit.bashesWithShield = kind.isBash && world.meleeBashSource().shieldRating != nil
        hit.wasBlocked = damage.wasBlocked
        hit.perkMultiplier = damage.strike.staggerMultiplier
        return hit
    }
}

nonisolated extension MeleeStrikeKind {
    /// The graph event whose race attack data holds the strike's stagger value.
    var attackEvent: String {
        switch self {
        case .normal: CombatGraphNames.attackStart
        case .power: CombatGraphNames.attackPowerStartInPlace
        case .bash: CombatGraphNames.bashStart
        case .powerBash: CombatGraphNames.bashPowerStart
        }
    }
}
