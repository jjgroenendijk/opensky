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
        groups.id(of: key) != nil && !bystanders.contains(key)
    }
}

extension CombatLoopRuntime.BehaviorDrive {
    /// One step of a fighter whose package ignores combat. When its combat behaviour stops,
    /// the package goes on from there.
    func standBy(
        _ actor: CombatActorObservation, target: MeleeTarget, world: any CombatLoopWorld
    ) {
        let key = actor.key
        owner.setTarget(target.key, of: key)
        guard CombatLoopRuntime.FightSteps(owner: owner).standBy(key) else { return }
        owner.stopCasts(of: key)
        owner.dropGraphSwing(of: key)
        world.stopCombatMovement(of: key)
        world.resumeCombatPackage(for: key)
    }
}

extension CombatLoopRuntime.FightSteps {
    /// - Returns: true in the step that stops the actor's own combat behaviour.
    func standBy(_ key: ReferenceKey) -> Bool {
        let isSearching = owner.groups.group(of: key)?.isSearching == true
        return machineBox(of: key).machine.standBy(
            seconds: CombatLoopRuntime.fixedStepSeconds, isSearching: isSearching
        )
    }
}
