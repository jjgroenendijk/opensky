// The air rules: air control, a fall off a ledge, the speed contacts take away, and a
// wedged character standing. Synthetic ground, no game assets.

@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct AirFrames: Sendable {
    let frames: Int
    let seconds: Float
    let speed: Float
    /// The speed left after the frames, with no input.
    let left: Float
}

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

        // Each frame closes 30 % of the gap to zero, so two frames keep 0.7 + 0.49 of one
        // ground step.
        #expect(abs(airSteps / groundStep - 1.19) < 0.01)
    }

    /// The share belongs to the frame, whatever its length: a frame of two physics steps
    /// takes it once, two frames of half a step take it twice, and a frame over 0.05 s
    /// counts as two updates while the character moves.
    @Test(arguments: [
        AirFrames(frames: 1, seconds: 1.0 / 60, speed: 300, left: 210),
        AirFrames(frames: 2, seconds: 1.0 / 240, speed: 300, left: 147),
        AirFrames(frames: 1, seconds: 0.06, speed: 300, left: 147),
        AirFrames(frames: 1, seconds: 0.06, speed: 20, left: 14),
        AirFrames(frames: 1, seconds: 0, speed: 300, left: 300)
    ])
    func aFrameTakesTheAirControlShareOnce(_ run: AirFrames) {
        var camera = FreeFlyCamera(position: SIMD3(0, 0, 5000), yaw: 0, pitch: 0)
        var controller = WalkController(cameraPosition: camera.position)
        controller.airVelocity = SIMD2(run.speed, 0)
        for _ in 0 ..< run.frames {
            controller.update(
                camera: &camera, input: CameraInput(dt: run.seconds), sampleGround: { _ in nil }
            )
        }
        #expect(abs(controller.airVelocity.x - run.left) < 0.1)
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
