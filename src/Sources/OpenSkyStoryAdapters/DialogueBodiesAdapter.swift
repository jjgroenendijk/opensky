// The bodies the use key can touch on an actor (docs/opensky/world/interaction.md).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

/// What `DialogueBodiesAdapter` reads from the session.
@MainActor
public protocol DialogueBodiesHost: AnyObject, SendableMetatype {
    var furniture: any FurniturePort { get }
    var ragdollWorld: any RagdollWorldPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `DialogueWorldAdapter`, over its own narrow host.
struct DialogueBodiesAdapter {
    let game: any DialogueBodiesHost

    /// Whether `ray` can reach the actor.
    func mayPick(_ actor: CombatActorObservation, along ray: InteractionRay) -> Bool {
        let half = game.streamer.npcBodyHalfExtents?(actor.key).map(simd_length) ?? 0
        return TalkTargetPicker.mayReach(actor.feet, along: ray, size: half * actor.scale)
    }

    /// The pick does not meet the hit bodies of a living actor whose race keeps them away
    /// from controllers (`race`).
    func fill(
        _ candidate: inout TalkCandidate, from actor: CombatActorObservation, race: Race?
    ) {
        candidate.bodyParts = longBodyParts(of: actor)
        let avoidsPick = race?.flags.contains(.bodyAvoidsControllers) == true && !actor.isDead
        candidate.hitBodies = avoidsPick ? [] : game.ragdollWorld.hitBodies(of: actor.key)
        candidate.isRefused = game.furniture.occupancies[actor.key]?.seat.seat.rules
            .disablesActivation == true
        candidate.isOffItsController = actor.isDead
            || game.furniture.occupancies[actor.key] != nil
    }

    /// A long body, such as a horse's, from its skeleton's bound; empty for an upright one.
    private func longBodyParts(of actor: CombatActorObservation) -> [TalkBodyPart] {
        guard
            let halfExtents = game.streamer.npcBodyHalfExtents?(actor.key),
            let shape = LongBodyShape(halfExtents: halfExtents, scale: actor.scale)
        else { return [] }
        return TalkBodyPart.parts(of: shape, feet: actor.feet, yaw: actor.yaw)
    }
}
