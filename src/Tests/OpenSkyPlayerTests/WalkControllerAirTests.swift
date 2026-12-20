// The air rules: air control, a fall off a ledge, the speed contacts take away, and a
// wedged character standing. Synthetic ground, no game assets.

@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct WalkControllerAirTests {
    @Test
    func aJumpKeepsMostOfItsSpeedWhenTheInputStops() {
        var camera = CapsuleCollisionTests.camera(feet: .zero)
        var controller = WalkController(cameraPosition: camera.position)
        Self.walk(&controller, &camera, forward: 1, steps: 30)
        let before = controller.feetPosition.x
        Self.walk(&controller, &camera, forward: 1, steps: 1)
        let groundStep = controller.feetPosition.x - before

        controller.knock(SIMD3(0, 0, 300))
        let start = controller.feetPosition.x
        Self.walk(&controller, &camera, forward: 0, steps: 2)
        let airSteps = controller.feetPosition.x - start

        // Each 1/120 s closes 1 - 0.7^0.5 of the gap to zero, so two steps keep
        // 0.7^0.5 + 0.7 of one ground step.
        #expect(abs(airSteps / groundStep - (Float(0.7).squareRoot() + 0.7)) < 0.01)
    }

    @Test
    func aWalkOffALedgeFallsFromRest() {
        var camera = CapsuleCollisionTests.camera(feet: .zero)
        var controller = WalkController(cameraPosition: camera.position)
        let ledge: WalkController.GroundSampler = { position in
            position.x < 20 ? TerrainGroundSample(height: 0, normal: SIMD3(0, 0, 1)) : nil
        }
        var firstAirborne: Float?
        for _ in 0 ..< 240 where firstAirborne == nil {
            WalkControllerSlopeTests.walk(
                &controller, camera: &camera, forward: 1, steps: 1, ground: ledge
            )
            if !controller.isGrounded {
                firstAirborne = controller.verticalVelocity
            }
        }
        #expect(firstAirborne == 0)
    }

    @Test
    func aFallTheContactsStopLosesItsSpeedButASlideKeepsIt() {
        var controller = WalkController(cameraPosition: SIMD3(0, 0, 500))
        controller.verticalVelocity = -120
        controller.stopFall(requested: -1, achieved: -0.55, dt: 1.0 / 120)
        #expect(controller.verticalVelocity == -120)
        controller.stopFall(requested: -1, achieved: -0.01, dt: 1.0 / 120)
        #expect(abs(controller.verticalVelocity + 1.2) < 1e-3)
    }

    @Test
    func aCharacterStillInTheAirForASecondStandsUntilItMovesAway() {
        var controller = WalkController(cameraPosition: SIMD3(0, 0, 500))
        controller.fallPeakZ = controller.feetPosition.z
        var stood = false
        for _ in 0 ..< 119 {
            stood = stood || controller.holdWedged(dt: WalkController.fixedTimeStep)
        }
        #expect(!stood)
        let standsAfterASecond = controller.holdWedged(dt: WalkController.fixedTimeStep * 2)
        #expect(standsAfterASecond)
        #expect(controller.isGrounded)

        controller.feetPosition.x += 60
        let holdsNearby = controller.holdWedged(dt: WalkController.fixedTimeStep)
        controller.feetPosition.x += 10
        let holdsAway = controller.holdWedged(dt: WalkController.fixedTimeStep)
        #expect(holdsNearby && !holdsAway)
        #expect(controller.wedgedAt == nil)
    }
}

extension WalkControllerAirTests {
    static func walk(
        _ controller: inout WalkController,
        _ camera: inout FreeFlyCamera,
        forward: Float,
        steps: Int
    ) {
        WalkControllerSlopeTests.walk(
            &controller, camera: &camera, forward: forward, steps: steps,
            ground: LocomotionBridgeTests.flatGround
        )
    }
}
