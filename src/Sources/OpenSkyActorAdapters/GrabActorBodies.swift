// The bodies of an actor that the player may hold: a dead actor's ragdoll, or, with the option
// on, a living actor's bodies where its animation holds them (docs/skyrim/physics/grab.md).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

struct GrabActorBody {
    let position: SIMD3<Float>
    let mass: Float
}

@MainActor
struct GrabActorBodies {
    let game: any PlayerGrabHost
    let grabsLiving: Bool

    /// One entry per ragdoll bone, the root first; nil for an actor the hand may not hold.
    func bodies(of key: ReferenceKey) -> [GrabActorBody]? {
        let runtime = game.ragdoll.runtime
        guard grabsLiving || runtime?.isDead(key) == true else { return nil }
        guard let instance = runtime?.world.instance(for: key) else { return living(key) }
        return instance.bodies.map {
            GrabActorBody(position: $0.position, mass: $0.definition.mass)
        }
    }

    /// The bodies of a living actor. A bone without a pose stays where the skeleton binds it.
    func living(_ key: ReferenceKey) -> [GrabActorBody]? {
        guard
            grabsLiving, game.ragdoll.runtime?.isDead(key) != true,
            let placed = game.streamer.referenceEntry(key: key)?.placedActor,
            let ragdoll = game.ragdoll.ragdollDefinition(of: key),
            let pose = game.animatedPose(for: key)
        else { return nil }
        let frame = game.streamer.drawnFrame(
            of: key, placed: placed.placement, scale: placed.scale
        )
        return ragdoll.bones.map { bone in
            let bodyToWorld = frame.actorToWorld
                * (pose[bone.boneName] ?? bone.bindBoneMatrix) * bone.bindBoneInverse
            let centre = bodyToWorld * SIMD4<Float>(bone.body.centerOfMass, 1)
            return GrabActorBody(
                position: SIMD3(centre.x, centre.y, centre.z), mass: bone.body.mass
            )
        }
    }
}
