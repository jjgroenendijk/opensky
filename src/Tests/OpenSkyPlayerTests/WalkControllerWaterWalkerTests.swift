// Synthetic water carries a water walker, and a horse cannot dive. No game assets.

import OpenSkyEngineTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct WalkControllerWaterWalkerTests {
    /// A 128-unit body is carried from 1.28 units on, and walks until it is 89.6 deep.
    @Test
    func theWaterCarriesAWaterWalkerFromOnePercent() {
        #expect(SwimRule.swims(Self.contact(0.01), body: .waterWalker))
        #expect(!SwimRule.swims(Self.contact(0.009), body: .waterWalker))
        #expect(SwimRule.swims(Self.contact(0.01, riseSpeed: 70), body: .waterWalker))
        #expect(!SwimRule.swims(Self.contact(0.01, riseSpeed: 71), body: .waterWalker))
        #expect(!SwimRule.playsSwim(submersion: 0.69, body: .waterWalker))
        #expect(SwimRule.playsSwim(submersion: 0.7, body: .waterWalker))
        #expect(SwimRule.playsSwim(submersion: 0.1, body: .normal))
    }

    @Test
    func oneStepOfGravityPushesADeepWaterWalkerUp() {
        #expect(SwimRule.waterWalkerVelocity(wanted: 5, depth: 11, gravityStep: 2) == 7)
        #expect(SwimRule.waterWalkerVelocity(wanted: 5, depth: 10, gravityStep: 2) == 5)
    }

    private static func contact(_ submersion: Float, riseSpeed: Float = 0) -> SwimContact {
        SwimContact(
            submersion: submersion, wasSwimming: false, hasGroundBelow: true, riseSpeed: riseSpeed
        )
    }

    @Test
    func aHorseNeverAsksToMoveDown() {
        #expect(SwimRule.wantedVertical(-40, body: .holdsDepth) == 0)
        #expect(SwimRule.wantedVertical(40, body: .holdsDepth) == 40)
        #expect(SwimRule.wantedVertical(-40, body: .normal) == -40)
        var speeds = ActorMovementSpeeds()
        #expect(speeds.swimBody == .normal)
        speeds.holdsSwimDepth = true
        #expect(speeds.swimBody == .holdsDepth)
        speeds.walksOnWater = true
        #expect(speeds.swimBody == .waterWalker)
    }

    /// The fall ends in the first step that finds the feet 0.01 of the body deep. A level
    /// look then keeps the depth.
    @Test
    func aWaterWalkerWalksAcrossALakeAtTheDepthItsFallReached() {
        let drive = Self.lake()
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, 5))
        var controller = WalkController(cameraPosition: camera.position)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 60)
        #expect(controller.isCarriedByWater)
        #expect(!controller.isSwimming)
        #expect(controller.isGrounded)
        #expect(controller.takeLanding() == nil)
        let depth = controller.feetPosition.z
        #expect((-10 ... -1.28).contains(depth))

        let start = controller.feetPosition.x
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 240)
        #expect(abs(controller.feetPosition.z - depth) < 0.001)
        #expect(controller.feetPosition.x > start + 100)
        #expect(drive.bridge.status.gait != .swim)
    }

    @Test
    func thePlayerIsHeldTenUnitsUnderTheSurface() {
        let drive = Self.lake()
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -200))
        var controller = WalkController(cameraPosition: camera.position)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 1)
        #expect(controller.feetPosition.z == -10)
        drive.look(pitch: -Float.pi / 3)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 60)
        #expect(controller.feetPosition.z == -10)
    }

    /// The push is one step of gravity: 686.6 / 120 units a second in a step of 1/120 s.
    @Test
    func anotherWaterWalkerRisesByOneStepOfGravityAStep() {
        let drive = Self.lake()
        drive.bridge.isPlayerGraph = false
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -50))
        var controller = WalkController(cameraPosition: camera.position)
        drive.run(&controller, camera: &camera, input: CameraInput(), steps: 60)
        #expect(abs(controller.feetPosition.z - (-50 + 60 * 686.6 / 14400)) < 0.05)
    }

    /// Looking up lifts it out of the water; it falls and the water catches it again.
    @Test
    func lookingUpLiftsAWaterWalkerOutAndItFallsBack() {
        let drive = Self.lake()
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -5))
        var controller = WalkController(cameraPosition: camera.position)
        drive.look(pitch: Float.pi / 3)
        var left = false
        for _ in 0 ..< 60 {
            drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 1)
            left = left || !controller.isCarriedByWater
        }
        #expect(left)
        drive.look(pitch: 0)
        drive.run(&controller, camera: &camera, input: CameraInput(), steps: 240)
        #expect(controller.isCarriedByWater)
        #expect((-10 ... -1.28).contains(controller.feetPosition.z))
    }

    /// Twice the height of a jump on land.
    @Test
    func aWaterWalkerJumpsTwiceAsHigh() {
        let drive = Self.lake()
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -5))
        var controller = WalkController(cameraPosition: camera.position)
        drive.run(&controller, camera: &camera, input: CameraInput(), steps: 5)
        var jump = CameraInput()
        jump.jump = true
        drive.run(&controller, camera: &camera, input: jump, steps: 1)
        #expect(!controller.isCarriedByWater)
        var top = controller.feetPosition.z
        for _ in 0 ..< 240 {
            drive.run(&controller, camera: &camera, input: CameraInput(), steps: 1)
            top = max(top, controller.feetPosition.z)
        }
        #expect(abs(top - 147) < 4)
        #expect(controller.isCarriedByWater)
    }

    private static func lake() -> SwimDrive {
        let drive = SwimDrive()
        drive.bridge.movement.walksOnWater = true
        return drive
    }

    @Test
    func aSwimmingHorseDoesNotDive() {
        let drive = SwimDrive()
        drive.bridge.movement.holdsSwimDepth = true
        let rest = SwimRule.restingFeetHeight(surface: 0, bodyHeight: PlayerCapsule.standard.height)
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, rest))
        var controller = WalkController(cameraPosition: camera.position)
        drive.look(pitch: -Float.pi / 3)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 180)

        #expect(controller.isSwimming)
        #expect(controller.feetPosition.z > rest - 2)
    }
}
