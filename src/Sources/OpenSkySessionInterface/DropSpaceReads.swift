// What a drop reads of the player's body and of the collision around the item.

import OpenSkyPhysics

extension WalkPort {
    /// The radius of the player's collision body.
    public var bodyRadius: Float {
        capsule.radius
    }

    public var eyeHeight: Float {
        capsule.eyeHeight
    }
}

extension CellStreamerCollisionPort {
    /// Whether a sphere touches neither the placed collision nor the land. A sphere with no
    /// size touches nothing.
    public func isClear(_ middle: SIMD3<Float>, radius: Float) -> Bool {
        guard radius > 0 else { return true }
        // The sweep tests its start first; the short travel only makes it a valid query.
        let query = ShapeSweepQuery.sphere(
            center: middle, radius: radius, direction: SIMD3(0, 0, 1), maximumDistance: 0.01
        )
        let shapes = staticCollisionCandidates(overlapping: query.bounds)
            + terrainCollisionCandidates(overlapping: query.bounds)
        return ShapeSweeper.firstHit(query: query, shapes: shapes) == nil
    }
}
