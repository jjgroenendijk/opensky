// A swimmer and a water walker: the same capsule against the same ground as a walker, moved
// by the pitch and the water instead of pulled down by gravity. See
// docs/skyrim/physics/ground-and-water-contact.md#water.

public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension WalkController {
    /// The velocity is new in every step, so neither gravity nor the push adds up. Rising
    /// ground lifts the feet as for a walker.
    mutating func swim(
        _ plan: LocomotionStepPlan, surface: Float, dt: Float, world: ContactWorld
    ) {
        verticalVelocity = swimVelocity(plan, surface: surface, gravityStep: Self.gravity * dt)
        let result = world.collider.move(
            from: feetPosition,
            displacement: SIMD3<Float>(0, 0, verticalVelocity * dt),
            query: world.collisionQuery
        )
        feetPosition = result.position
        hasUnresolvedPenetration = hasUnresolvedPenetration || result.hasUnresolvedPenetration
        var ground = walkableGround(result.contacts)
        if ground != nil, verticalVelocity < 0 {
            verticalVelocity = 0
        }
        if let terrain = touchTerrain(world, isSupported: ground != nil) {
            ground = terrain
        }
        guard plan.swimBody == .waterWalker else {
            // The swim rule reads `isGrounded` as "walkable ground below", so search for it.
            land(on: ground ?? probeGround(world))
            return
        }
        if plan.holdsRestDepth {
            feetPosition.z = max(feetPosition.z, surface - SwimRule.waterWalkerDepth)
        }
        // The water holds it up, so nothing treats it as a body in the air.
        land(on: ground ?? GroundContact(normal: SIMD3(0, 0, 1), material: nil))
    }

    private func swimVelocity(
        _ plan: LocomotionStepPlan, surface: Float, gravityStep: Float
    ) -> Float {
        let wanted = plan.swimVerticalVelocity
        guard plan.swimBody != .waterWalker else {
            return SwimRule.waterWalkerVelocity(
                wanted: wanted, depth: surface - feetPosition.z, gravityStep: gravityStep
            )
        }
        return SwimRule.verticalVelocity(
            wanted: wanted,
            submersion: SwimRule.submersion(
                surface: surface, feetHeight: feetPosition.z, bodyHeight: capsule.height
            ),
            gravityStep: gravityStep
        )
    }
}

nonisolated extension ActorMovementSpeeds {
    public var swimBody: SwimBody {
        if walksOnWater { return .waterWalker }
        return holdsSwimDepth ? .holdsDepth : .normal
    }
}
