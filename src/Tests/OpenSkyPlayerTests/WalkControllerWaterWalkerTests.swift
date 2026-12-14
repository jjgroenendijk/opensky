// A water walker stands on synthetic water, and a horse cannot dive. No game assets.

import OpenSkyEngineTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct WalkControllerWaterWalkerTests {
    @Test
    func aWaterWalkerStandsTenUnitsUnderTheSurface() {
        #expect(SwimRule.waterWalkerFloor(surface: 0, ground: -300) == -10)
        #expect(SwimRule.waterWalkerFloor(surface: 0, ground: 5) == 5)
        #expect(SwimRule.waterWalkerFloor(surface: 0, ground: nil) == -10)
        #expect(SwimRule.waterWalkerFloor(surface: nil, ground: -300) == -300)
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

    @Test
    func aWaterWalkerWalksAcrossALakeWithoutSwimming() {
        let lake = SwimDrive()
        lake.bridge.movement.walksOnWater = true
        let drive = SwimDrive(
            bridge: lake.bridge,
            ground: WalkController.waterWalkerGround(lake.ground) { _ in 0 }
        )
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, 20))
        var controller = WalkController(cameraPosition: camera.position)
        var swam = false
        for _ in 0 ..< 240 {
            drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 1)
            swam = swam || controller.isSwimming
        }

        #expect(!swam)
        #expect(controller.isGrounded)
        #expect(abs(controller.feetPosition.z + 10) < 0.5)
        #expect(controller.feetPosition.x > 100)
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
