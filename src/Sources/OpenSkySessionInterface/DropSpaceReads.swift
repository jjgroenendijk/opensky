// What a drop reads of the player's body and of the collision around the item.

public import OpenSkyCombatInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyPhysics

extension WalkPort {
    /// The radius of the player's collision body.
    public var bodyRadius: Float {
        capsule.radius
    }

    public var eyeHeight: Float {
        capsule.eyeHeight
    }
}

/// The Havok layers that the ray and the sphere of a drop pass through
/// (docs/skyrim/items/dropped-items.md).
nonisolated private enum DropLayers {
    /// Loose items and weapons, projectiles, water, triggers, small debris, invisible walls,
    /// and dead bodies.
    static let unseen: Set<UInt8> = [4, 5, 6, 11, 12, 19, 27, 32]
}

/// Everything that stops a dropped item: the collision, the land, and the living actors.
public struct DropObstacles {
    private let collision: any CellStreamerCollisionPort
    private let bodies: [StaticCollisionShape]

    /// The capsule and the hit bodies of each living actor but the player stop the item.
    public init(
        collision: any CellStreamerCollisionPort, actors: [CombatActorObservation] = [],
        hitBodies: (ReferenceKey) -> [StaticCollisionShape] = { _ in [] }
    ) {
        self.collision = collision
        bodies = actors.filter { $0.key != .player && !$0.isDead }.flatMap { actor in
            let target = MeleeTarget(key: actor.key, feet: actor.feet, capsule: actor.capsule)
            return [target.body] + hitBodies(actor.key)
        }
    }

    /// The placed and moving collision and the bodies within `bounds`, without the land. A
    /// shape whose mesh gives no layer counts.
    public func shapes(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        collision.collisionCandidates(overlapping: bounds).filter { shape in
            shape.layer.map { !DropLayers.unseen.contains($0) } ?? true
        } + bodies.filter { $0.bounds.overlaps(bounds) }
    }

    /// Whether a sphere overlaps nothing. A sphere with no size touches nothing.
    public func isClear(_ middle: SIMD3<Float>, radius: Float) -> Bool {
        // An item that stops exactly against a wall touches it but for rounding.
        let rounding = 8 * max(middle.x.ulp, middle.y.ulp, middle.z.ulp, radius.ulp)
        guard radius > rounding else { return true }
        // The sweep tests its start first; the short travel only makes it a valid query.
        let query = ShapeSweepQuery.sphere(
            center: middle, radius: radius - rounding,
            direction: SIMD3(0, 0, 1), maximumDistance: rounding / 2
        )
        let found = shapes(overlapping: query.bounds)
            + collision.terrainCollisionCandidates(overlapping: query.bounds)
        return ShapeSweeper.firstHit(query: query, shapes: found) == nil
    }
}
