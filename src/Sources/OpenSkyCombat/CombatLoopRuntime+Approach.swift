// What the approach rule reads about one fight: the group on the target and how both sides
// move. See docs/skyrim/combat/approach.md.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.BehaviorInputReads {
    func fillApproachInputs(
        _ inputs: inout CombatBehaviorInputs,
        of fight: (actor: CombatActorObservation, target: MeleeTarget),
        world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        inputs.groupSize = groupSize(around: target.key, joinedBy: actor.key)
        CombatLoopRuntime.BehaviorStrikes(owner: owner).track(MeleeTarget(
            key: actor.key, feet: actor.feet, capsule: actor.capsule
        ))
        inputs.actorVelocity = owner.archers.targetTracks[actor.key]?.velocity ?? .zero
        // The speeds only place the target's retreat on the pace scale.
        let away = target.feet - actor.feet
        guard
            simd_dot(
                SIMD2(inputs.targetVelocity.x, inputs.targetVelocity.y), SIMD2(away.x, away.y)
            ) > 0
        else { return }
        inputs.walkRunSpeeds = world.combatWalkRunSpeeds(of: actor.key)?.scaled(by: actor.scale)
    }

    /// The actors that fight `target`, with `actor`.
    private func groupSize(around target: ReferenceKey, joinedBy actor: ReferenceKey) -> Int {
        1 + owner.behaviors.count(where: { key, machine in
            key != actor && machine.isEngaged && owner.targets[key] == target
        })
    }
}
