// A swing whose attack the actor's graph refuses: the attack drops out and the pick draws
// again. See docs/skyrim/combat/blocking.md#loops-that-run-together.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyPhysics

/// What the graph refused of the swing that starts now.
nonisolated struct NPCRefusedAttacks: Equatable, Sendable {
    /// The lowercased events.
    var events: Set<String> = []
    /// When the attack drawn last had started before, because a refused one never starts.
    var earlierUse: TimeInterval?
}

extension CombatLoopRuntime.BehaviorStrikes {
    /// Draws again after the graph refused the swing. True when a kill move started instead.
    func redrawRefusedSwing(
        of actor: CombatActorObservation, at target: MeleeTarget,
        weapons: (right: MeleeWeaponProfile, left: MeleeWeaponProfile?),
        world: any CombatLoopWorld
    ) -> Bool {
        let key = actor.key
        guard
            owner.swings.graphSwings.contains(key),
            let event = owner.swings.pickedAttacks[key]?.event,
            world.combatGraphTook(event, on: key) == false
        else { return false }
        guard owner.machines[key]?.phase == .windup, owner.machines[key]?.isBashing == false else {
            owner.dropGraphSwing(of: key)
            return false
        }
        let name = event.lowercased()
        owner.attackUses[key]?[name] = owner.swings.refusals[key]?.earlierUse
        owner.swings.refusals[key, default: NPCRefusedAttacks()].events.insert(name)
        owner.swings.graphSwings.remove(key)
        owner.updateBehavior(of: key) { $0.graphRefusedSwing() }
        var hand = owner.strikes[key]?.hand ?? .right
        if hand == .dual {
            // Only the right hand's pick draws a dual-wield attack.
            hand = .right
            owner.strikes[key]?.start(dual: true, hand: .right)
        }
        let swing = NPCSwing(
            hand: hand, weapons: hand.weapons(right: weapons.right, left: weapons.left),
            shoots: false
        )
        return startSwing(swing, by: actor, at: target, world: world)
    }
}
