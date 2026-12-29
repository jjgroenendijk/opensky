// Actors in a fight whose package has the Ignore Combat flag: they keep a group, a target
// list, and a target, and do nothing for the fight. See
// docs/skyrim/combat/groups.md#ignore-combat.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics

extension CombatLoopRuntime {
    /// Whether `key` is in a fight and acts in it. An actor whose package ignores combat is
    /// in combat for scripts and conditions, but its package rules treat it as free.
    public func actsInFight(_ key: ReferenceKey) -> Bool {
        machines[key]?.isEngaged == true && !bystanders.contains(key)
    }
}

extension CombatLoopRuntime.BehaviorDrive {
    /// One step of a fighter whose package ignores combat. When its combat behaviour stops,
    /// the package goes on from there.
    func standBy(
        _ actor: CombatActorObservation, target: MeleeTarget, influence: ActorMagicInfluence,
        world: any CombatLoopWorld
    ) {
        let key = actor.key
        owner.setTarget(target.key, of: key)
        var inputs = CombatBehaviorInputs(
            actorPosition: actor.feet, targetPosition: target.feet,
            awareness: world.combatAwareness(of: key, toward: target.key),
            reach: 0, healthFraction: world.combatHealthFraction(of: key), isTargetAlive: true,
            isForced: owner.engagesWithoutPerceiving(key), influence: influence
        )
        inputs.mayStartCombat = world.combatMayStart(key)
        guard CombatLoopRuntime.FightSteps(owner: owner).standBy(key, inputs: inputs)
        else { return }
        owner.stopCasts(of: key)
        owner.dropGraphSwing(of: key)
        world.stopCombatMovement(of: key)
        world.resumeCombatPackage(for: key)
    }
}

extension CombatLoopRuntime.FightSteps {
    /// - Returns: true in the step that stops the actor's own combat behaviour.
    func standBy(_ key: ReferenceKey, inputs: CombatBehaviorInputs) -> Bool {
        let box = machineBox(of: key)
        let wasEngaged = box.isEngaged
        let stops = box.machine.standBy(
            seconds: CombatLoopRuntime.fixedStepSeconds, inputs: inputs
        )
        noteEngagement(of: key, was: wasEngaged, now: box.isEngaged, inputs: inputs)
        return stops
    }

    /// What follows when an actor enters or leaves combat in this step.
    func noteEngagement(
        of key: ReferenceKey, was wasEngaged: Bool, now isEngaged: Bool,
        inputs: CombatBehaviorInputs
    ) {
        if wasEngaged != isEngaged {
            owner.playerGroup = nil
        }
        if !wasEngaged, isEngaged, let world = owner.world {
            CombatFightJoining(owner: owner).noteEnteredCombat(
                key, provoked: owner.provoked.contains(key), world: world
            )
        } else if wasEngaged, !isEngaged {
            CombatFightJoining(owner: owner).forgetMark(of: key)
        }
        if isEngaged, inputs.awareness.isDetected {
            owner.provoked.remove(key)
        }
    }
}
