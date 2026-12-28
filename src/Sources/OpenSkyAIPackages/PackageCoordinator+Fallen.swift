// The package of an actor that is knocked down or paralysed stands still until the actor is up
// (docs/skyrim/physics/ragdoll.md#the-walk-and-the-package).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension PackageCoordinator {
    /// Notes who lies now. A walk that ended because something held the actor before it fell is
    /// asked for again.
    func noteFallen(in runtime: inout ActorPackageRuntime) {
        for actor in registeredActors.keys {
            let lies = world?.packageActorLies(actor) == true
            guard runtime.setFallen(lies, actor: actor), !lies else { continue }
            if executions[actor]?.runner.mover != nil {
                movement.walkOn(actor)
            }
        }
    }

    /// True while a living actor lies or gets up. The dead run no package at all.
    func isFallen(_ actor: ReferenceKey) -> Bool {
        runtime?.isFallen(actor) == true && world?.packageActorActivity(actor) != .dead
    }
}

nonisolated extension ActorPackageRuntime {
    /// The pick countdown and the hour check wait too. True when this is a change.
    mutating func setFallen(_ isFallen: Bool, actor: ReferenceKey) -> Bool {
        guard let state = actors[actor], state.isFallen != isFallen else { return false }
        actors[actor]?.isFallen = isFallen
        return true
    }

    func isFallen(_ actor: ReferenceKey) -> Bool {
        actors[actor]?.isFallen ?? false
    }
}
