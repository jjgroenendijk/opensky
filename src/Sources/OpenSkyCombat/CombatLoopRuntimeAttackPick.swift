// Which ATKD attack an NPC's swing starts, chosen when the swing starts. The rules live
// in `NPCAttackPick`; see docs/skyrim/combat/attack-data.md ("The AI's pick").

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyPhysics

/// What the pick gives a swing that is about to start.
enum NPCAttackChoice: Equatable {
    /// The actor has no attack list, so it swings without attack data.
    case plain
    /// No attack of its list may start.
    case none
    case attack(NPCAttack)

    var attack: NPCAttack? {
        guard case let .attack(attack) = self else { return nil }
        return attack
    }
}

extension CombatLoopRuntime.BehaviorInputReads {
    /// Picks `actor`'s attack for a swing that starts now and notes when it started.
    func pickAttack(
        for swing: NPCSwing, bash: Bool = false, by actor: CombatActorObservation,
        at target: MeleeTarget, world: any CombatLoopWorld
    ) -> NPCAttackChoice {
        owner.swings.pickedAttacks[actor.key] = nil
        guard !swing.shoots else { return .plain }
        let all = world.combatAttacks(of: actor.key)
        guard !all.isEmpty else { return .plain }
        let list = clipped(all, of: actor.key, world: world)
        let reach = attackReach(for: swing, bash: bash, of: (actor, target), world: world)
        let now = owner.stepSeconds
        var situation = NPCAttackSituation()
        situation.pool = bash ? .bash : swing.hand == .left ? .leftHand : .general
        let targetPhase = owner.machines[target.key]?.phase
        situation.targetIsStaggered = targetPhase == .staggered
        situation.targetBlocksTowardAttacker = targetPhase == .blocking
        situation.stamina = world.combatStamina(of: actor.key) ?? 1
        situation.secondsSinceUse = (owner.attackUses[actor.key] ?? [:])
            .mapValues { Float(now - $0) }
        situation.refused = owner.swings.refusals[actor.key]?.events ?? []
        situation.weights = world.combatStyle(of: actor.key)?.attackWeights ?? NPCAttackWeights()
        situation.holdsTwoWeapons = world.combatLeftWeapon(of: actor.key) != nil
        let direction = owner.facing(from: actor.feet, toward: target.feet, fallback: actor.yaw)
        guard
            let attack = NPCAttackPick.choose(
                list, situation: situation, aim: (actor.yaw, direction),
                roll: { owner.unitRoll() }, reaches: { reach?.passes($0) ?? true }
            )
        else { return .none }
        owner.swings.pickedAttacks[actor.key] = attack
        if attack.isDualWield, swing.hand == .right {
            owner.strikes[actor.key]?.swingBoth()
        }
        let name = attack.event.lowercased()
        owner.swings.refusals[actor.key, default: NPCRefusedAttacks()].earlierUse =
            owner.attackUses[actor.key]?[name]
        owner.attackUses[actor.key, default: [:]][name] = now
        return .attack(attack)
    }
}

extension CombatLoopRuntime.BehaviorInputReads {
    /// The entries whose event the actor's project has clips for at its hand types now;
    /// all of them while that data is not loaded.
    func clipped(
        _ list: [RaceAttack], of actor: ReferenceKey, world: any CombatLoopWorld
    ) -> [RaceAttack] {
        guard
            let events = world.combatAttackEvents(
                of: actor, right: world.combatWeapon(of: actor).handType,
                left: leftHand(of: actor, world: world)
            )
        else { return list }
        return list.filter { $0.event.map { events.contains($0.lowercased()) } ?? false }
    }
}

extension CombatLoopRuntime {
    /// A value in 0 ..< 1 from the combat loop's seeded stream.
    func unitRoll() -> Float {
        Float(staggerRandom.next() % 10000) / 10000
    }
}
