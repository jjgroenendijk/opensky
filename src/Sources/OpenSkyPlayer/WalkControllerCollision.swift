// Static mesh horizontal response, and the ramp a step contact turns into.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyRenderCore
import simd

nonisolated extension WalkController {
    /// Slides along walls and climbs steps. A step's contact normal keeps its flat part and
    /// gets an up part of 1, so the body meets the edge as a ramp
    /// (docs/skyrim/physics/ground-and-water-contact.md#steps).
    mutating func moveHorizontal(
        from start: SIMD3<Float>,
        displacement: SIMD3<Float>,
        collider: CapsuleWorldCollider,
        collisionQuery: CollisionQuery
    ) -> HorizontalMove {
        stepContact = nil
        let direct = collider.move(from: start, displacement: displacement, query: collisionQuery)
        let steps = CapsuleCollisionContact.steps(among: direct.contacts)
        guard let first = steps.first else { return HorizontalMove(result: direct, support: nil) }
        let left = displacement - (direct.position - start)
        let blocked = Self.alongWalls(SIMD2(left.x, left.y), contacts: direct.contacts)
        let lifts = steps.map { ($0, Self.rampLift($0, blocking: blocked)) }
        let (step, lift) = lifts.max { $0.1 < $1.1 } ?? (first, 0)
        let support = step.point.map {
            CapsuleStepSupport(height: $0.z, material: step.material)
        }
        // A body that already rises fast enough does not touch the ramp.
        let rise = lift - max(verticalVelocity, 0) * stepTime
        guard rise > 0 else { return HorizontalMove(result: direct, support: support) }
        stepContact = step.point
        let raised = collider.move(
            from: direct.position, displacement: SIMD3(0, 0, rise), query: collisionQuery
        )
        let across = collider.move(
            from: raised.position, displacement: SIMD3(blocked, 0), query: collisionQuery
        )
        return HorizontalMove(
            result: CapsuleMoveResult(
                position: across.position,
                contacts: across.contacts,
                hasUnresolvedPenetration: raised.hasUnresolvedPenetration
                    || across.hasUnresolvedPenetration
            ),
            support: support
        )
    }

    /// `move` without the parts that go into the walls among `contacts`.
    static func alongWalls(
        _ move: SIMD2<Float>, contacts: [CapsuleCollisionContact]
    ) -> SIMD2<Float> {
        var result = move
        for wall in contacts where wall.isSteep && !wall.isStep {
            guard let away = wall.flatDirection else { continue }
            result -= min(simd_dot(result, away), 0) * away
        }
        return result
    }

    /// How far the ramp of `step` lifts a body whose flat move `blocked` goes into it.
    static func rampLift(_ step: CapsuleCollisionContact, blocking blocked: SIMD2<Float>) -> Float {
        let away = SIMD2(step.normal.x, step.normal.y)
        return max(-simd_dot(blocked, away), 0)
    }

    func isHorizontallyBlocked(
        _ result: CapsuleMoveResult,
        start: SIMD3<Float>,
        desired: SIMD3<Float>
    ) -> Bool {
        let desiredLength = simd_length(SIMD2<Float>(desired.x, desired.y))
        guard desiredLength > Float.ulpOfOne else { return false }
        return horizontalProgress(result.position - start, along: desired)
            < desiredLength - 0.05
    }

    func horizontalProgress(_ delta: SIMD3<Float>, along desired: SIMD3<Float>) -> Float {
        let horizontal = SIMD2<Float>(desired.x, desired.y)
        let length = simd_length(horizontal)
        guard length > Float.ulpOfOne else { return 0 }
        return simd_dot(SIMD2<Float>(delta.x, delta.y), horizontal / length)
    }

    /// The material of the flattest walkable contact, which is the one the
    /// weight is on: several shapes can touch the capsule at once — a floor and
    /// the wall beside it — and only the floor is what is being stood on.
    /// Contacts that name no material are skipped rather than winning, so a
    /// material-less decoration touching the foot does not silence the step.
    func walkableMaterial(_ contacts: [CapsuleCollisionContact]) -> FormID? {
        contacts
            .filter { isWalkable($0.normal) && $0.material != nil }
            .max { $0.normal.z < $1.normal.z }?
            .material
    }

    func isWalkable(_ normal: SIMD3<Float>) -> Bool {
        let minimumUp = cosf(MatrixMath.radians(fromDegrees: Self.maximumSlopeDegrees))
        return normal.z >= minimumUp
    }
}
