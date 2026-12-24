// Controller behavior under injected movement tuning. Synthetic collision
// geometry only; no game content.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct WalkControllerConfigurationTests {
    @Test
    func injectedStepHeightChangesObstacleAcceptance() {
        let floor = DynamicBodyScene.quad(
            SIMD3(-200, -200, 0), SIMD3(200, -200, 0),
            SIMD3(200, 200, 0), SIMD3(-200, 200, 0)
        )
        let step = DynamicBodyScene.box(center: SIMD3(140, 0, 10), half: SIMD3(100, 100, 10))
        var lowCamera = camera()
        var highCamera = camera()
        var low = WalkController(
            cameraPosition: lowCamera.position,
            configuration: configuration(stepHeight: 12)
        )
        var high = WalkController(
            cameraPosition: highCamera.position,
            configuration: configuration(stepHeight: 24)
        )
        let query = DynamicBodyScene.candidateQuery([floor, step])
        drive(controller: &low, camera: &lowCamera, query: query)
        drive(controller: &high, camera: &highCamera, query: query)

        #expect(low.feetPosition.x < 23)
        #expect(high.feetPosition.x > 80)
        #expect(abs(high.feetPosition.z - 20) < 0.1)
    }

    @Test
    func aRiserAboveTheStepHeightClimbsOnlyAsAStairOfAnyHeight() {
        let stair = FormID(0x5)
        let floor = DynamicBodyScene.quad(
            SIMD3(-200, -200, 0), SIMD3(200, -200, 0),
            SIMD3(200, 200, 0), SIMD3(-200, 200, 0)
        )
        var stairs = configuration(stepHeight: 31)
        stairs.stairMaterials = [stair]
        func reach(_ riser: Float, material: FormID?) -> SIMD3<Float> {
            let step = DynamicBodyScene.box(
                center: SIMD3(140, 0, riser / 2), half: SIMD3(100, 100, riser / 2),
                material: material
            )
            var camera = camera()
            var controller = WalkController(cameraPosition: camera.position, configuration: stairs)
            drive(
                controller: &controller, camera: &camera,
                query: DynamicBodyScene.candidateQuery([floor, step])
            )
            return controller.feetPosition
        }

        #expect(reach(30, material: nil).x > 80)
        #expect(reach(34, material: nil).x < 23)
        let stairTop = reach(34, material: stair)
        #expect(stairTop.x > 80)
        #expect(abs(stairTop.z - 34) < 0.1)
        // The Stair flag has no height limit.
        #expect(reach(44, material: stair).x > 80)
    }

    private func drive(
        controller: inout WalkController,
        camera: inout FreeFlyCamera,
        query: @escaping WalkController.CollisionQuery
    ) {
        for _ in 0 ..< 100 {
            controller.update(
                camera: &camera,
                input: CameraInput(moveForward: 1, dt: WalkController.fixedTimeStep),
                sampleGround: { _ in nil },
                collisionQuery: query
            )
        }
    }

    private func camera() -> FreeFlyCamera {
        FreeFlyCamera(
            position: SIMD3(0, 0, PlayerCapsule.standard.eyeHeight),
            yaw: 0,
            pitch: 0
        )
    }

    private func configuration(stepHeight: Float) -> PlayerMovementConfiguration {
        PlayerMovementConfiguration(
            walkSpeed: MovementSetting(value: 180, source: "test"),
            runSpeed: MovementSetting(value: 360, source: "test"),
            stepHeight: MovementSetting(value: stepHeight, source: "test")
        )
    }
}
