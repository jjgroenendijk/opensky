// An actor far below the land is put back on it, unless something holds its body
// (docs/skyrim/ai/navigation.md#the-height-of-the-ground).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import simd
import Testing

struct WalkControllerLandRaiseTests {
    private static func controller(feetHeight: Float) -> WalkController {
        WalkController(
            cameraPosition: CapsuleCollisionTests.camera(feet: SIMD3(0, 0, feetHeight)).position
        )
    }

    @Test(arguments: [(Float(-31), Float(0)), (-29, -29), (10, 10)])
    func onlyFeetMoreThan30BelowTheLandAreRaised(feet: Float, expected: Float) {
        var controller = Self.controller(feetHeight: feet)
        let raised = controller.raiseToLand(0)
        #expect(raised == (feet == -31))
        #expect(controller.feetPosition.z == expected)
    }

    @Test func aSupportedBodyAndAPlaceWithoutLandAreLeftAlone() {
        var controller = Self.controller(feetHeight: -500)
        let raisedWithoutLand = controller.raiseToLand(nil)
        #expect(!raisedWithoutLand)
        controller.isGrounded = true
        let raisedWhileHeld = controller.raiseToLand(0)
        #expect(!raisedWhileHeld)
        #expect(controller.feetPosition.z == -500)
    }

    /// The floor of a cave holds the body below the land; without it, the land takes it back.
    @Test(arguments: [true, false])
    func anActorStaysOnACaveFloorBelowTheLand(hasFloor: Bool) {
        let floor = StaticCollisionShape(
            reference: FormID(0x900), transform: MatrixMath.translation(SIMD3(0, 0, -510)),
            geometry: .box(halfExtents: SIMD3(400, 400, 10)),
            bounds: ModelBounds(min: SIMD3(-400, -400, -520), max: SIMD3(400, 400, -500))
        )
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -500))
        var controller = WalkController(cameraPosition: camera.position)
        for _ in 0 ..< 60 {
            controller.update(
                camera: &camera, input: CameraInput(dt: 1.0 / 60),
                sampleGround: { _ in TerrainGroundSample(height: 0, normal: SIMD3(0, 0, 1)) },
                collisionQuery: { _ in hasFloor ? [floor] : [] }
            )
        }
        #expect(controller.isGrounded)
        #expect(abs(controller.feetPosition.z - (hasFloor ? -500 : 0)) < 1)
    }
}
