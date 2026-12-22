// A swimmer: the same capsule against the same ground as a walker, moved by its pitch and
// held at the swim submersion instead of pulled down by gravity. See
// docs/skyrim/physics/ground-and-water-contact.md#water.

import OpenSkyPhysics
import simd

nonisolated extension WalkController {
    struct SwimStep {
        let surface: Float
        /// Vertical speed the swimmer asks for, from its pitch and any current.
        let wantedVelocity: Float
    }

    /// `SwimRule.verticalVelocity`: a swimmer at the surface sinks back to the swim
    /// submersion, and one under water keeps its depth. Rising ground lifts the feet as for
    /// a walker.
    mutating func swim(_ water: SwimStep, dt: Float, world: ContactWorld) {
        verticalVelocity = SwimRule.verticalVelocity(
            wanted: water.wantedVelocity,
            submersion: SwimRule.submersion(
                surface: water.surface, feetHeight: feetPosition.z, bodyHeight: capsule.height
            ),
            gravityStep: Self.gravity * dt
        )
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
        // The swim rule reads `isGrounded` as "walkable ground below", so search for it.
        land(on: ground ?? probeGround(world))
    }
}
