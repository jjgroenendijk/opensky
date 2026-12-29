// The runtime's side of the places around a target: what a styled fighter reads of its
// place, and the booking its step asks for.
// See docs/skyrim/combat/movement.md#places-around-the-target.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.BehaviorInputReads {
    /// Fills the places round the target of a styled fighter. Arcs of fighters that left the
    /// fight are freed first; one that turned to another target keeps its arc until it books there.
    func fillPlaceInputs(
        _ inputs: inout CombatBehaviorInputs,
        of fight: (actor: CombatActorObservation, target: MeleeTarget), world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        guard owner.styleTuning(of: actor.key) != nil else { return }
        let runtime = owner
        var book = runtime.places[target.key] ?? CombatPlaceBook()
        book.keep { runtime.machines[$0]?.isEngaged == true }
        runtime.places[target.key] = book.arcs.isEmpty ? nil : book
        inputs.place.own = book.arcs[actor.key]
        inputs.place.others = book.arcs.filter { $0.key != actor.key }.map(\.value)
        inputs.place.body = CombatPlaceBody(
            halfSide: world.combatHalfSide(of: actor.key) ?? inputs.actorRadius
        )
    }
}

extension CombatLoopRuntime {
    /// The bearing, in degrees, of the place `key` holds around its target.
    func placeDegrees(of key: ReferenceKey) -> Float? {
        MachineSetup(owner: self).placeDegrees(of: key)
    }
}
