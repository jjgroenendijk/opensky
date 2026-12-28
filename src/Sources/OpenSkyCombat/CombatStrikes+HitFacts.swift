// What the hit reaction rule reads of an attack and of its target: the stagger values,
// the guard, the target's state, and the direction of the hit.
// See docs/skyrim/combat/hit-reactions.md.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

extension CombatShared.CombatStrikes {
    /// The facts of the attack that `event` starts. An attacker without attack data for
    /// it has an attack stagger of 0. `blocks` replaces the facing rule for an arrow.
    func hitFacts(
        attacker: ReferenceKey, target: ReferenceKey, event: String, weaponStagger: Float,
        blocks: Bool? = nil
    ) -> HitReactionFacts {
        let world = shared.world
        var facts = HitReactionFacts()
        facts.weaponStagger = weaponStagger
        facts.attackStagger = world.attackData(of: attacker, event: event)?.stagger ?? 0
        facts.bowStaggerBonus = value("BowStaggerBonus", of: attacker) ?? 0
        facts.attackerBlock = combatBlockSkill(of: attacker)
        facts.targetMass = value("Mass", of: target) ?? 1
        facts.targetBlocks = blocks ?? (meleeBlock(of: target, from: attacker) != nil)
        if facts.targetBlocks {
            facts.targetBlock = combatBlockSkill(of: target)
            facts.guardArmor = shieldRating(of: target) ?? drawnWeapon(of: target)
                .map(HitReactionRule.guardArmor) ?? 0
        }
        facts.targetReacts = reactsToHits(target)
        noteState(of: target, in: &facts)
        facts.targetRuns = isRunning(target)
        facts.direction = direction(from: target, to: attacker)
        return facts
    }

    /// Whether `attacker` stands within the hit cone on either side of `target`'s heading.
    func faces(_ target: ReferenceKey, _ attacker: ReferenceKey) -> Bool {
        let turn = direction(from: target, to: attacker)
        return min(turn, 1 - turn) * 360 <= shared.staggers.hitCone
    }

    /// The clockwise turn from `target`'s heading to `attacker`, as a part of a full turn.
    private func direction(from target: ReferenceKey, to attacker: ReferenceKey) -> Float {
        guard let struck = place(target) else { return 0 }
        return HitReactionFacts.direction(
            targetFacing: struck.facing, target: struck.feet, attacker: place(attacker)?.feet
        )
    }

    /// Whether a hit can stagger `target`: it lives, takes damage, and is not in a kill
    /// move or a knock state.
    private func reactsToHits(_ target: ReferenceKey) -> Bool {
        let world = shared.world
        return (world.health(of: target)?.current ?? 1) > 0
            && world.takesDamage(target)
            && !world.isInKillMove(target)
            && !world.movement.isKnockedDown(target)
            && !world.movement.isRagdolling(target)
    }

    /// Reads the present speed: neither the gait an actor wants nor its approach counts.
    private func isRunning(_ key: ReferenceKey) -> Bool {
        let movement = shared.world.movement
        let scale = key == .player ? 1 : shared.world.residentActor(key: key)?.scale ?? 1
        return movement.walkRunSpeeds(of: key)?.scaled(by: scale).isRunning(
            at: movement.presentSpeed(of: key), share: shared.staggers.runningShare
        ) ?? false
    }

    private func noteState(of target: ReferenceKey, in facts: inout HitReactionFacts) {
        guard target != .player else {
            let state = shared.melee?.state
            facts.targetAttacks = state?.attackPhase == .windup || state?.attackPhase == .swinging
            facts.targetStaggered = state?.isStaggering ?? false
            return
        }
        let phase = shared.loop?.machines[target]?.phase
        facts.targetRecoils = shared.loop?.isRecoiling(target) ?? false
        facts.targetStaggered = phase == .staggered && !facts.targetRecoils
        facts.targetAttacks = phase == .windup
    }

    /// The kind of the weapon in `key`'s right hand, or nil while it is not drawn.
    private func drawnWeapon(of key: ReferenceKey) -> CombatHandType? {
        if key == .player {
            guard let melee = shared.melee, melee.state.drawState.isWeaponInHand else {
                return nil
            }
            return melee.weapon.handType
        }
        guard let loop = shared.loop, loop.drawState(of: key)?.isWeaponInHand == true else {
            return nil
        }
        return loop.world?.combatWeapon(of: key).handType
    }

    private func value(_ name: String, of key: ReferenceKey) -> Float? {
        ActorValueIdentity.index(named: name).flatMap { shared.world.actorValues(of: key)?($0) }
    }

    private func place(_ key: ReferenceKey) -> (feet: SIMD3<Float>, facing: Float)? {
        if key == .player {
            return (shared.meleeAttacker.feet, shared.meleeAttacker.facing)
        }
        return shared.world.residentActor(key: key).map { ($0.feet, $0.yaw) }
    }
}
