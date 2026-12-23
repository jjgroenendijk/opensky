// The other characters the player's walk meets: each actor's controller as a wall, and the
// keyframed hit bodies of a race with `DATA` flag `0x40000`, such as a dragon's wings, and of
// a seated actor (docs/skyrim/physics/character-contacts.md,
// docs/skyrim/world/furniture.md#sitting-down-and-standing-up).

public import OpenSkyAIPackages
import OpenSkyCombat
import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension RagdollWorldAdapter {
    /// How far from the player an actor's hit bodies are posed at all, units.
    static let hitBodyReach: Float = 2048

    /// The bodies within `bounds`: `controllers` gives the walls of the standing actors and
    /// walkers but those it is passed. The actors of a pair the player plays are left out:
    /// the pair places them on one mark. A seated actor's controller meets no other one, so
    /// its body stands in for it.
    public func characterBodies(
        standing: [NPCNeighbour], overlapping bounds: ModelBounds,
        controllers: (Set<ReferenceKey>) -> [StaticCollisionShape]
    ) -> [StaticCollisionShape] {
        var excluded: Set<ReferenceKey> = [.player]
        if let pair = game.idleWorld.idles.pairedAnimation(of: .player) {
            excluded.formUnion([pair.lead, pair.partner])
        }
        let bodies = HitBodies(owner: self)
        let present = standing.map(\.key).filter { !excluded.contains($0) }
        let hit = present.flatMap { bodies.posed(of: $0, near: bounds) }
        let seated = present.filter { !bodies.collision(of: $0).controllerCollides }
        return (controllers(excluded.union(seated)) + hit).filter { $0.bounds.overlaps(bounds) }
    }

    public func hitBodies(of key: ReferenceKey) -> [StaticCollisionShape] {
        HitBodies(owner: self).touchable(of: key)
    }
}

extension RagdollWorldAdapter {
    /// The keyframed hit bodies of one actor, posed from its ragdoll.
    struct HitBodies {
        let owner: RagdollWorldAdapter

        /// A seat or a vehicle changes what an actor collides as.
        func collision(of actor: ReferenceKey) -> ActorCollisionState {
            owner.game.idleWorld.idles.seatedCollision.state(
                of: actor,
                vehicle: owner.game.vehicleWorld.vehicles.core.links[actor]?.carrier,
                usesNoControllerLayer: owner.game.effectsWorld.race(of: actor)?.flags
                    .contains(.bodyAvoidsControllers) == true
            )
        }

        /// The posed hit bodies of `actor` while they are on `L_BIPED_NO_CC`.
        func posed(of actor: ReferenceKey, near bounds: ModelBounds) -> [StaticCollisionShape] {
            guard
                collision(of: actor).bodyLayer == ActorCollisionState.bipedNoControllerLayer,
                let pose = owner.poseReads.ragdollPose(of: actor)
            else { return [] }
            let origin = pose.actorToWorld.columns.3
            let centre = bounds.centre
            guard
                simd_distance(SIMD2(origin.x, origin.y), SIMD2(centre.x, centre.y))
                <= RagdollWorldAdapter.hitBodyReach
            else { return [] }
            return posed(of: actor, at: pose)
        }

        /// The bodies the crosshair can touch: the ragdoll's own while one runs, or the
        /// animated ones.
        func touchable(of actor: ReferenceKey) -> [StaticCollisionShape] {
            if let ragdoll = owner.game.ragdoll.runtime?.world.instance(for: actor) {
                return ragdoll.bodies.flatMap { $0.placedShapes() }
            }
            return owner.poseReads.ragdollPose(of: actor).map { posed(of: actor, at: $0) } ?? []
        }

        func posed(
            of actor: ReferenceKey, at pose: RagdollActorPose
        ) -> [StaticCollisionShape] {
            owner.game.ragdoll.ragdollDefinition(of: actor)?.keyframedShapes(
                animatedBoneMatrices: pose.animatedBoneMatrices, actorToWorld: pose.actorToWorld,
                owner: HitBodyOwner(key: actor, reference: pose.reference, cell: pose.cell)
            ) ?? []
        }
    }
}
