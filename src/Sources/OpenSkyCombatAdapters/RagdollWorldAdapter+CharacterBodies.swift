// The other characters the player's walk meets: each actor's controller as a wall, and the
// keyframed hit bodies of a race with `DATA` flag `0x40000`, such as a dragon's wings
// (docs/skyrim/physics/character-contacts.md).

public import OpenSkyAIPackages
import OpenSkyCombat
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
    /// the pair places them on one mark.
    public func characterBodies(
        standing: [NPCNeighbour], overlapping bounds: ModelBounds,
        controllers: (Set<ReferenceKey>) -> [StaticCollisionShape]
    ) -> [StaticCollisionShape] {
        var excluded: Set<ReferenceKey> = [.player]
        if let pair = game.idleWorld.idles.pairedAnimation(of: .player) {
            excluded.formUnion([pair.lead, pair.partner])
        }
        let hit = standing.filter { !excluded.contains($0.key) }
            .flatMap { HitBodies(owner: self).posed(of: $0.key, near: bounds) }
        return (controllers(excluded) + hit).filter { $0.bounds.overlaps(bounds) }
    }
}

extension RagdollWorldAdapter {
    /// The keyframed hit bodies of one actor, posed from its ragdoll.
    struct HitBodies {
        let owner: RagdollWorldAdapter

        /// The posed hit bodies of `actor` when its race puts them on `L_BIPED_NO_CC`.
        func posed(of actor: ReferenceKey, near bounds: ModelBounds) -> [StaticCollisionShape] {
            let game = owner.game
            guard
                game.effectsWorld.race(of: actor)?.flags.contains(.bodyAvoidsControllers) == true,
                let pose = owner.poseReads.ragdollPose(of: actor)
            else { return [] }
            let origin = pose.actorToWorld.columns.3
            let centre = bounds.centre
            guard
                simd_distance(SIMD2(origin.x, origin.y), SIMD2(centre.x, centre.y))
                <= RagdollWorldAdapter.hitBodyReach,
                let definition = game.ragdoll.ragdollDefinition(of: actor)
            else { return [] }
            return definition.keyframedShapes(
                animatedBoneMatrices: pose.animatedBoneMatrices, actorToWorld: pose.actorToWorld,
                owner: HitBodyOwner(key: actor, reference: pose.reference, cell: pose.cell)
            )
        }
    }
}
