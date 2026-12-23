// One NPC blow, landed through the player's own hit path: the pinned 15.4 damage
// formula, the health write, the hit spell, the script event, and, on the player, the
// skill uses; then the hit reactions of both sides. See docs/skyrim/combat/behavior.md.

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

/// Part of `CombatLoopRuntime`: what one NPC blow does to its target.
@MainActor
struct CombatNPCBlowLanding {
    let world: any CombatLoopWorld
    let settings: CombatSettings
    let skillUses: MeleeSkillUseSettings
    let staggers: StaggerSettings
    /// The bash damage ranges.
    var powerAttacks = PowerAttackSettings.vanilla
    /// The hand whose weapon lands.
    var hand = MeleeStrikeHand.right
    /// What a UseWeapon package changes about the blow.
    var options: WeaponUseOptions = []

    /// What a blow leaves for the runtime to note.
    struct BlowReaction {
        /// The trace entry of a blow on the player; nil for a blow on an NPC.
        var hit: CombatIncomingHit?
        /// The target blocked, and the attacker recoils.
        let recoils: Bool
        /// The target's graph took a stagger or a large recoil.
        let staggers: Bool
    }

    /// The damage the blow would apply, without landing it.
    func appliedDamage(
        by actor: ReferenceKey, weapon: MeleeWeaponProfile, on target: ReferenceKey,
        attack: NPCAttack? = nil
    ) -> Float {
        damage(
            of: Self.blow(by: actor, weapon: weapon, attack: attack), weapon: weapon, on: target
        ).applied
    }

    /// Returns the reactions of both sides. `random` is drawn from only for the
    /// recoil and stagger rolls.
    func land(
        from actor: (key: ReferenceKey, feet: SIMD3<Float>),
        weapon strike: (profile: MeleeWeaponProfile, attack: NPCAttack?),
        to target: ReferenceKey, random: inout ConditionRandom
    ) -> BlowReaction {
        let (actor, feet) = actor
        let attack = strike.attack
        let weapon = options.contains(.dealsNoDamage) ? strike.profile.harmless : strike.profile
        let isKnown = !options.contains(.hidesAttacker)
        var blow = Self.blow(by: actor, weapon: weapon, attack: attack)
        blow.hand = hand
        let damage = damage(of: blow, weapon: weapon, on: target)
        let landed = isKnown
            ? world.applyCombatBlow(damage.applied, to: target, blow: blow)
            : world.applyCombatDamage(damage.applied, to: target)
        if landed {
            if isKnown {
                world.applyCombatHitSpell(blow, on: target)
            }
            passDisease(of: blow, to: target, random: &random)
            if
                let knockdown = attack?.data.knockdown, knockdown > 0,
                world.combatHealth(of: target) > 0
            {
                world.knockDownCombatTarget(
                    target, from: feet, magnitude: knockdown,
                    staggerMult: damage.strike.staggerMultiplier
                )
            }
        }
        if damage.wasBlocked {
            world.applyCombatBlockStamina(damage, to: target)
        }
        // The reverse of the player's own swing dispatch: the target's scripts get
        // `OnHit` with this actor as `akAggressor`.
        var event = ScriptHitEvent(
            target: target,
            aggressor: actor,
            source: weapon.weapon,
            isPowerAttack: attack?.isPowerAttack ?? false,
            isBlocked: damage.wasBlocked,
            damage: landed ? damage.applied : 0
        )
        event.isNonHostile = weapon.isNonHostile
        event.isFromNobody = !isKnown
        world.reportScriptHit(event)
        if target == world.combatPlayer.key {
            noteSkillUse(from: actor, weapon: weapon, result: (damage, landed))
        }
        return react(
            to: (blow, weapon), on: target, result: (damage, landed), random: &random
        )
    }

    /// The hit reactions of one landed blow, raised on the target's graph: the stagger,
    /// then the Block Hit.
    private func react(
        to strike: (blow: CombatBlow, weapon: MeleeWeaponProfile), on target: ReferenceKey,
        result: (damage: MeleeDamageResult, landed: Bool), random: inout ConditionRandom
    ) -> BlowReaction {
        let (blow, weapon) = strike
        let (actor, damage) = (blow.attacker, result.damage)
        let isPlayerTarget = target == world.combatPlayer.key
        var hit = HitReactionHit()
        hit.facts = world.combatHitFacts(
            from: actor, on: target, event: blow.attackEvent ?? CombatGraphNames.attackStart,
            weaponStagger: weapon.stagger
        )
        hit.handType = weapon.handType
        hit.isBash = blow.kind.isBash
        hit.bashesWithShield = blow.kind.isBash && world.combatShieldRating(of: actor) != nil
        hit.wasBlocked = damage.wasBlocked
        hit.isPlayerTarget = isPlayerTarget
        hit.dealsDamage = result.landed && damage.applied > 0
        hit.perkMultiplier = damage.strike.staggerMultiplier
        let reaction = HitReactionRule.reaction(hit, roll: random.percent(), settings: staggers)
        world.noteCombatHitReaction(HitReactionReport(
            attacker: actor, target: target, hit: hit, reaction: reaction
        ))
        let staggers = raise(reaction, direction: hit.facts.direction, on: target)
        var played = staggers
        if reaction.blockHit {
            let graph = isPlayerTarget ? nil : target
            played = world.raiseCombatEvent(CombatGraphNames.blockHitStart, on: graph) || played
        }
        return BlowReaction(
            hit: isPlayerTarget ? CombatIncomingHit(damage: damage, playedReaction: played) : nil,
            recoils: reaction.attackerRecoils,
            staggers: staggers
        )
    }

    static func blow(
        by actor: ReferenceKey, weapon: MeleeWeaponProfile, attack: NPCAttack? = nil
    ) -> CombatBlow {
        var blow = CombatBlow(
            attacker: actor,
            weapon: weapon.weapon,
            handType: weapon.handType,
            kind: kind(of: attack),
            baseDamage: weapon.damage
        )
        blow.attackEvent = attack?.event
        return blow
    }

    static func kind(of attack: NPCAttack?) -> MeleeStrikeKind {
        guard let attack else { return .normal }
        if attack.isBash {
            return attack.isPowerAttack ? .powerBash : .bash
        }
        return attack.isPowerAttack ? .power : .normal
    }

    // MARK: - Private

    /// A landed blow, blocked or not, rolls the disease of its own attack against the
    /// target's resistance. The roll is drawn only for an attack that carries one, so
    /// other fights draw the same.
    private func passDisease(
        of blow: CombatBlow, to target: ReferenceKey, random: inout ConditionRandom
    ) {
        guard
            let disease = world.combatAttackDisease(
                of: blow.attacker, event: blow.attackEvent ?? CombatGraphNames.attackStart
            )
        else { return }
        let roll = random.percent()
        guard
            DiseaseContraction.contracts(resist: world.combatDiseaseResist(of: target), roll: roll)
        else { return }
        world.contractCombatDisease(disease, on: target)
    }

    private func damage(
        of blow: CombatBlow, weapon: MeleeWeaponProfile, on target: ReferenceKey
    ) -> MeleeDamageResult {
        let strike = world.combatStrike(blow, on: target)
        return MeleeDamage.resolve(
            weapon: blow.kind.isBash ? bashing(weapon, blow: blow, strike: strike) : weapon,
            block: world.combatBlock(of: target),
            settings: settings,
            blockSkill: world.combatBlockSkill(of: target),
            bonusMultiplier: world.combatBlockMultiplier(of: target),
            strike: strike
        )
    }

    /// A bash deals the bash damage of the attacker's shield, or else its weapon, instead
    /// of the weapon's own (docs/skyrim/combat/blocking.md#bash).
    private func bashing(
        _ weapon: MeleeWeaponProfile, blow: CombatBlow, strike: WeaponStrike
    ) -> MeleeWeaponProfile {
        let source = BashSource(
            weaponDamage: weapon.damage,
            shieldRating: world.combatShieldRating(of: blow.attacker),
            blockSkill: world.combatBlockSkill(of: blow.attacker)
        )
        return weapon.dealing(damage: strike.bashMultiplier * MeleeBash.damage(
            source, isPlayer: false, isPower: blow.kind == .powerBash, settings: powerAttacks
        ))
    }

    /// The reverse of the player's own swing report. NPC blows are plain swings, and
    /// progression decides who advances (the player only).
    private func noteSkillUse(
        from actor: ReferenceKey,
        weapon: MeleeWeaponProfile,
        result: (damage: MeleeDamageResult, landed: Bool)
    ) {
        let (damage, landed) = result
        let blow = MeleeSkillUseBlow(
            attacker: actor,
            target: world.combatPlayer.key,
            handType: weapon.handType,
            damage: damage,
            landed: landed
        )
        for use in MeleeSkillUses.events(for: blow, settings: skillUses) {
            world.reportSkillUse(use)
        }
    }

    /// Raises the large recoil or the stagger on the target's graph. The two stagger
    /// variables are written before the event, so the stagger behaviour reads this blow's
    /// numbers. Returns whether the graph declared the event.
    private func raise(
        _ reaction: HitReaction, direction: Float, on target: ReferenceKey
    ) -> Bool {
        let graph = target == world.combatPlayer.key ? nil : target
        if reaction.largeRecoil {
            return world.raiseCombatEvent(CombatGraphNames.recoilLargeStart, on: graph)
        }
        guard let magnitude = reaction.staggerMagnitude else { return false }
        write(magnitude, named: CombatGraphNames.staggerMagnitude, on: graph)
        write(direction, named: CombatGraphNames.staggerDirection, on: graph)
        return world.raiseCombatEvent(CombatGraphNames.staggerStart, on: graph)
    }

    private func write(_ value: Float, named name: String, on actor: ReferenceKey?) {
        if let actor {
            world.writeCombatActorVariable(.real(value), named: name, on: actor)
        } else {
            world.writeCombatVariable(.real(value), named: name)
        }
    }
}
