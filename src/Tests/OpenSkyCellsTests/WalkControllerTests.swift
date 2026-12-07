// Walk controller math over synthetic terrain only: fixed/clamped stepping,
// gravity/snap, slope rejection, walk/run speeds, streamed-cell seams.

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyTerrain
import simd
import Testing

struct WalkControllerTests {
    private static let up = SIMD3<Float>(0, 0, 1)

    @Test
    func settlesCapsuleOnGroundAndPlacesCameraAtEyeHeight() {
        var camera = FreeFlyCamera(
            position: SIMD3<Float>(0, 0, PlayerCapsule.standard.eyeHeight),
            yaw: 0,
            pitch: 0
        )
        var controller = WalkController(cameraPosition: camera.position)
        controller.update(
            camera: &camera,
            input: CameraInput(dt: WalkController.fixedTimeStep),
            sampleGround: Self.flatGround
        )

        #expect(controller.isGrounded)
        #expect(controller.feetPosition.z == 0)
        #expect(camera.position.z == PlayerCapsule.standard.eyeHeight)
    }

    @Test
    func movementIsHorizontalEvenWhenLookingUp() {
        var camera = Self.camera(pitch: .pi / 3)
        var controller = WalkController(cameraPosition: camera.position)
        Self.settle(&controller, camera: &camera)
        controller.update(
            camera: &camera,
            input: CameraInput(moveForward: 1, dt: 1 / 60),
            sampleGround: Self.flatGround
        )

        #expect(controller.feetPosition.x > 0)
        #expect(abs(controller.feetPosition.z) < 1e-6)
    }

    @Test
    func runSpeedIsTwiceWalkSpeed() {
        var walkCamera = Self.camera()
        var runCamera = Self.camera()
        var walker = WalkController(cameraPosition: walkCamera.position)
        var runner = WalkController(cameraPosition: runCamera.position)
        Self.settle(&walker, camera: &walkCamera)
        Self.settle(&runner, camera: &runCamera)

        walker.update(
            camera: &walkCamera,
            input: CameraInput(moveForward: 1, dt: 0.1),
            sampleGround: Self.flatGround
        )
        runner.update(
            camera: &runCamera,
            input: CameraInput(moveForward: 1, boost: true, dt: 0.1),
            sampleGround: Self.flatGround
        )
        #expect(abs(runner.feetPosition.x / walker.feetPosition.x - 2) < 1e-5)
    }

    @Test
    func injectedWalkAndRunSpeedsDriveDistance() {
        let configuration = PlayerMovementConfiguration(
            walkSpeed: MovementSetting(value: 40, source: "test"),
            runSpeed: MovementSetting(value: 140, source: "test"),
            stepHeight: MovementSetting(value: 32, source: "test")
        )
        var walkCamera = Self.camera()
        var runCamera = Self.camera()
        var walker = WalkController(
            cameraPosition: walkCamera.position,
            configuration: configuration
        )
        var runner = WalkController(
            cameraPosition: runCamera.position,
            configuration: configuration
        )
        Self.settle(&walker, camera: &walkCamera)
        Self.settle(&runner, camera: &runCamera)

        walker.update(
            camera: &walkCamera,
            input: CameraInput(moveForward: 1, dt: 0.1),
            sampleGround: Self.flatGround
        )
        runner.update(
            camera: &runCamera,
            input: CameraInput(moveForward: 1, boost: true, dt: 0.1),
            sampleGround: Self.flatGround
        )
        #expect(abs(walker.feetPosition.x - 4) < 0.01)
        #expect(abs(runner.feetPosition.x - 14) < 0.01)
    }

    @Test
    func aSteepFaceRisingAboveTheFeetBlocksTheMove() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        Self.settle(&controller, camera: &camera)
        let start = controller.feetPosition
        let steep = simd_normalize(SIMD3<Float>(-2, 0, 1))

        controller.update(
            camera: &camera,
            input: CameraInput(moveForward: 1, dt: 0.1)
        ) { position in
            position.x > start.x
                ? TerrainGroundSample(height: (position.x - start.x) * 2, normal: steep)
                : TerrainGroundSample(height: 0, normal: Self.up)
        }
        #expect(abs(controller.feetPosition.x - start.x) < 0.01)
        #expect(controller.isGrounded)
    }

    @Test
    func frameTimeClampsToOneTenthSecond() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        Self.settle(&controller, camera: &camera)
        controller.update(
            camera: &camera,
            input: CameraInput(moveForward: 1, dt: 10),
            sampleGround: Self.flatGround
        )
        #expect(
            abs(
                controller.feetPosition.x - PlayerMovementConfiguration.synthetic.walkSpeed.value
                    * 0.1
            ) < 0.01
        )
    }

    @Test
    func fixedStepsMatchAcrossFramePartitions() {
        var oneCamera = Self.camera()
        var sixCamera = Self.camera()
        var one = WalkController(cameraPosition: oneCamera.position)
        var six = WalkController(cameraPosition: sixCamera.position)
        Self.settle(&one, camera: &oneCamera)
        Self.settle(&six, camera: &sixCamera)

        one.update(
            camera: &oneCamera,
            input: CameraInput(moveForward: 1, dt: 0.1),
            sampleGround: Self.flatGround
        )
        for _ in 0 ..< 6 {
            six.update(
                camera: &sixCamera,
                input: CameraInput(moveForward: 1, dt: 1 / 60),
                sampleGround: Self.flatGround
            )
        }
        #expect(simd_distance(one.feetPosition, six.feetPosition) < 1e-4)
    }

    @Test
    func gravityFallsWithoutGround() {
        var camera = Self.camera(z: 1000)
        var controller = WalkController(cameraPosition: camera.position)
        controller.update(
            camera: &camera,
            input: CameraInput(dt: 0.1),
            sampleGround: { _ in nil }
        )
        #expect(controller.verticalVelocity < 0)
        #expect(camera.position.z < 1000)
        #expect(!controller.isGrounded)
    }

    @Test
    func crossesThreeResidentCellsWithoutLosingGround() throws {
        var composition = CellSceneComposition()
        for x in 0 ... 3 {
            let coordinate = CellCoordinate(x: Int32(x), y: 0)
            let field = try #require(TerrainHeightFieldTests.field(
                coordinate: coordinate,
                height: 25
            ))
            composition.setCell(
                TerrainHeightFieldTests.cell(field: field),
                at: coordinate
            )
        }
        var camera = FreeFlyCamera(
            position: SIMD3<Float>(64, 2048, 25 + PlayerCapsule.standard.eyeHeight),
            yaw: 0,
            pitch: 0
        )
        var controller = WalkController(cameraPosition: camera.position)
        controller.update(
            camera: &camera,
            input: CameraInput(dt: WalkController.fixedTimeStep),
            sampleGround: composition.sampleTerrain
        )
        #expect(controller.isGrounded)

        while camera.position.x < 2.5 * TerrainMeshBuilder.cellSize {
            controller.update(
                camera: &camera,
                input: CameraInput(moveForward: 1, boost: true, dt: 0.1),
                sampleGround: composition.sampleTerrain
            )
            #expect(controller.isGrounded)
            #expect(abs(controller.feetPosition.z - 25) < 1e-5)
        }
        #expect(CellGridManager.cellCoordinate(for: camera.position).x >= 2)
    }

    @Test
    func aKnockbackPushesThePlayerAndFadesOnTheGround() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        Self.settle(&controller, camera: &camera)
        controller.knock(SIMD3(300, 0, 0))
        controller.update(
            camera: &camera, input: CameraInput(dt: 0.1), sampleGround: Self.flatGround
        )
        let pushed = controller.feetPosition.x
        #expect(pushed > 10)
        for _ in 0 ..< 30 {
            controller.update(
                camera: &camera, input: CameraInput(dt: 0.1), sampleGround: Self.flatGround
            )
        }
        #expect(simd_length(controller.knockback) < 1)
        #expect(controller.feetPosition.x < pushed + 300)
    }

    @Test
    func aHugeKnockbackIsCapped() {
        var controller = WalkController(cameraPosition: Self.camera().position)
        controller.knock(SIMD3(1e9, 0, 1e9))
        #expect(simd_length(controller.knockback) <= WalkController.maximumKnockbackSpeed)
        #expect(controller.verticalVelocity <= WalkController.maximumKnockbackSpeed)
    }

    private static func camera(pitch: Float = 0, z: Float? = nil) -> FreeFlyCamera {
        FreeFlyCamera(
            position: SIMD3<Float>(0, 0, z ?? PlayerCapsule.standard.eyeHeight),
            yaw: 0,
            pitch: pitch
        )
    }

    private static func settle(
        _ controller: inout WalkController,
        camera: inout FreeFlyCamera
    ) {
        controller.update(
            camera: &camera,
            input: CameraInput(dt: WalkController.fixedTimeStep),
            sampleGround: flatGround
        )
    }

    private static func flatGround(_: SIMD2<Float>) -> TerrainGroundSample? {
        TerrainGroundSample(height: 0, normal: up)
    }
}
