// One drawn shape as the use key's exact test meets it.
// Rule: docs/skyrim/world/activation-pick.md#the-test-against-the-drawn-model.

public import simd

nonisolated public enum DrawnPickShape: Sendable {
    /// A skinned shape: the sphere around its bones where they are now, in the world.
    case sphere(BoundingSphere)
    /// A shape without a skin; `transform` places its node in the world.
    case triangles(vertices: [SIMD3<Float>], indices: [UInt32], transform: float4x4)
}

nonisolated extension BoundingSphere {
    /// Whether a cast of `length` from `start` tests what the sphere holds.
    public func isPickable(from start: SIMD3<Float>, within length: Float) -> Bool {
        radius > 0 && simd_distance(center, start) <= radius + length
    }

    /// Whether a ray along the unit vector `direction` enters the sphere or starts inside it.
    public func isMet(from start: SIMD3<Float>, along direction: SIMD3<Float>) -> Bool {
        let offset = center - start
        let ahead = max(simd_dot(offset, direction), 0)
        return simd_length(offset - direction * ahead) <= radius
    }

    /// How far the centre is from `start`, when a ray along the unit vector `direction` meets
    /// the sphere and the centre is not behind `start`.
    public func pickDistance(
        from start: SIMD3<Float>, along direction: SIMD3<Float>
    ) -> Float? {
        let offset = center - start
        let ahead = simd_dot(offset, direction)
        guard ahead >= 0, simd_length(offset - direction * ahead) <= radius else { return nil }
        return simd_length(offset)
    }
}
