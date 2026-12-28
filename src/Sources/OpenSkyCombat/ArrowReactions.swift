// How the target of a landed arrow reacts: the stamina of its block, the stagger, and the
// Block Hit, by the rules of a melee hit. See docs/skyrim/combat/hit-reactions.md.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM

@MainActor
struct ArrowReactions {
    let shared: CombatShared
    let loop: CombatLoopRuntime

    /// The target when the hit staggers it. A spell projectile has no stagger value, so its
    /// magnitude is 0.
    func land(_ trace: ProjectileTrace, bow: MeleeWeaponProfile) -> ReferenceKey? {
        guard let target = trace.target, trace.spellHit == nil, trace.appliedDamage > 0
        else { return nil }
        let hit = reactionHit(trace, on: target, bow: bow)
        let settings = loop.tuning.staggers
        if let damage = trace.blow?.damage {
            shared.strikes.applyBlockStamina(
                damage, stagger: HitReactionRule.magnitude(hit, settings: settings), to: target
            )
        }
        let reaction = HitReactionRule.reaction(
            hit, roll: loop.staggerRandom.percent(), settings: settings
        )
        shared.note(HitReactionReport(
            attacker: trace.shooter ?? .player, target: target, hit: hit, reaction: reaction
        ))
        if let magnitude = reaction.staggerMagnitude {
            write(magnitude, named: CombatGraphNames.staggerMagnitude, on: target)
            write(hit.facts.direction, named: CombatGraphNames.staggerDirection, on: target)
            raise(CombatGraphNames.staggerStart, on: target)
        }
        if reaction.blockHit {
            raise(CombatGraphNames.blockHitStart, on: target)
        }
        return reaction.staggerMagnitude == nil ? nil : target
    }

    private func reactionHit(
        _ trace: ProjectileTrace, on target: ReferenceKey, bow: MeleeWeaponProfile
    ) -> HitReactionHit {
        var hit = HitReactionHit()
        let attacker = trace.shooter ?? .player
        let fromPlayer = attacker == .player
        hit.handType = fromPlayer ? bow.handType : trace.arrow?.handType ?? .bow
        hit.facts = shared.strikes.hitFacts(
            attacker: attacker, target: target,
            event: hit.handType == .crossbow
                ? ArcheryGraphNames.crossbowAttackStart : ArcheryGraphNames.bowAttackStart,
            weaponStagger: fromPlayer ? bow.stagger : trace.arrow?.stagger ?? 0,
            blocks: trace.blow?.damage.block != nil
        )
        hit.wasBlocked = trace.blow?.damage.wasBlocked ?? false
        hit.isMelee = false
        hit.isPlayerTarget = target == .player
        hit.perkMultiplier = shared.perks.staggerMultiplier(from: attacker, on: target)
        return hit
    }

    private func write(_ value: Float, named name: String, on target: ReferenceKey) {
        let movement = shared.world.movement
        if target == .player {
            movement.writePlayerGraphVariable(.real(value), named: name)
        } else {
            movement.writeActorGraphVariable(.real(value), named: name, on: target)
        }
    }

    private func raise(_ event: String, on target: ReferenceKey) {
        let movement = shared.world.movement
        if target == .player {
            movement.raisePlayerGraphEvent(event)
        } else {
            _ = movement.raiseActorGraphEvent(event, on: target)
        }
    }
}
