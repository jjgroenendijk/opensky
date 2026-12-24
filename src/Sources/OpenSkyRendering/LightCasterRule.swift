// Which shapes cast from a hemisphere or omni light
// (docs/skyrim/rendering/shadows.md#what-casts-into-a-paraboloid-view).

/// What decides whether a shape casts. Its `Cast_Shadows` flag plays no part.
nonisolated struct LightCasterShape {
    /// Blended, or a refraction shape.
    let isSeeThrough: Bool
    let isDistantLOD: Bool
    let isEffect: Bool
    let alpha: Float

    var casts: Bool {
        !isSeeThrough && !isDistantLOD && !isEffect && alpha >= 1
    }
}

nonisolated enum LightCasterRule {
    /// Whether an instance that fades still casts. `distance` is its distance fade, nil when it
    /// is gone; `others` are its other fades. All run from 0 for whole to 1 for gone. A
    /// paraboloid view takes only a whole instance.
    static func casts(distance: Float?, others: [Float], isParaboloid: Bool) -> Bool {
        guard let distance, others.allSatisfy({ $0 < 1 }) else { return false }
        return !isParaboloid || (distance <= 0 && others.allSatisfy { $0 <= 0 })
    }
}
