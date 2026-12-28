// Which actor the melee magnetism rule works on: the last one the crosshair line touches.
// docs/skyrim/combat/assist.md#melee-magnetism.

public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated public enum MeleeMagnetismPick {
    /// The crosshair line is a ball of this radius that moves along the ray.
    public static let ballRadius: Float = 16

    /// The last actor whose capsule the ball touches before it has gone `wallDistance`.
    public static func lastActor(
        along ray: InteractionRay, actors: [MeleeTarget], wallDistance: Float? = nil
    ) -> ReferenceKey? {
        let length = min(ray.maximumDistance, wallDistance ?? .infinity)
        let end = ray.origin + ray.direction * length
        var last: (key: ReferenceKey, distance: Float)?
        for actor in actors {
            let closest = MeleeHitDetector.closestApproach(
                first: (ray.origin, end), second: actor.segment
            )
            guard
                simd_distance(closest.onFirst, closest.onSecond)
                <= actor.capsule.radius + ballRadius
            else { continue }
            let travel = simd_dot(closest.onFirst - ray.origin, ray.direction)
            if travel.isFinite, travel > last?.distance ?? -.greatestFiniteMagnitude {
                last = (actor.key, travel)
            }
        }
        return last?.key
    }
}
