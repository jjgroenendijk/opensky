// Swimming against synthetic water and ground: when it starts and stops, the resting depth,
// diving by pitch, walking out onto a shore, a steep shore, and the jump out of the water.
// No game assets.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

struct SwimRuleTests {
    @Test
    func submersionIsTheFeetDepthOverTheBodyHeight() {
        #expect(SwimRule.submersion(surface: 0, feetHeight: -96, bodyHeight: 128) == 0.75)
        #expect(SwimRule.submersion(surface: 0, feetHeight: -500, bodyHeight: 128) == 1)
        #expect(SwimRule.submersion(surface: 0, feetHeight: 10, bodyHeight: 128) == 0)
    }

    @Test
    func depthAloneStartsASwim() {
        #expect(SwimRule.swims(Self.contact(0.7, swimming: false, ground: true)))
        #expect(!SwimRule.swims(Self.contact(0.69, swimming: false, ground: false)))
        #expect(!SwimRule.swims(Self.contact(0.9, swimming: false, ground: false, rising: true)))
    }

    @Test
    func aSwimStopsInShallowWaterOnlyWithGroundBelow() {
        #expect(!SwimRule.swims(Self.contact(0.69, swimming: true, ground: true)))
        #expect(SwimRule.swims(Self.contact(0.7, swimming: true, ground: true)))
        #expect(SwimRule.swims(Self.contact(0.2, swimming: true, ground: false)))
        #expect(!SwimRule.swims(Self.contact(0.005, swimming: true, ground: false)))
    }

    @Test
    func aStillSwimmerRestsAtTheSwimSubmersion() {
        #expect(abs(SwimRule.restingFeetHeight(surface: 0, bodyHeight: 128) + 89.6) < 1e-3)
    }

    @Test
    func atTheSurfaceASwimmerCannotRiseAndSinks() {
        #expect(SwimRule.verticalVelocity(wanted: 40, submersion: 0.6, gravityStep: 2) == -2)
        #expect(SwimRule.verticalVelocity(wanted: -40, submersion: 0.6, gravityStep: 2) == -42)
    }

    @Test
    func underWaterASwimmerKeepsItsWantedSpeed() {
        #expect(SwimRule.verticalVelocity(wanted: 40, submersion: 0.8, gravityStep: 2) == 40)
        #expect(SwimRule.verticalVelocity(wanted: 0, submersion: 1, gravityStep: 2) == 0)
    }

    @Test
    func thePitchTurnsTheForwardSpeed() {
        let turned = SwimRule.pitched(forwardSpeed: 80.1, pitch: -Float.pi / 6)
        #expect(abs(turned.share - 0.866) < 1e-3)
        #expect(abs(turned.vertical + 40.05) < 1e-2)
        #expect(SwimRule.pitched(forwardSpeed: 80, pitch: 0.00005) == (1, 0))
    }

    @Test
    func onlyASwimmerAtTheSurfaceJumpsOut() {
        #expect(SwimRule.canJumpOut(submersion: 0.69, depth: 88, body: .normal))
        #expect(!SwimRule.canJumpOut(submersion: 0.7, depth: 89.6, body: .normal))
        #expect(SwimRule.canJumpOut(submersion: 1, depth: 349, body: .waterWalker))
        #expect(!SwimRule.canJumpOut(submersion: 1, depth: 350, body: .waterWalker))
    }

    static func contact(
        _ submersion: Float, swimming: Bool, ground: Bool, rising: Bool = false
    ) -> SwimContact {
        SwimContact(
            submersion: submersion, wasSwimming: swimming, hasGroundBelow: ground,
            riseSpeed: rising ? 1 : 0
        )
    }
}

struct WalkControllerSwimTests {
    @Test
    func aStillSwimmerSettlesAtTheSwimSubmersion() {
        let drive = SwimDrive()
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(-2000, 0, -120))
        var controller = WalkController(cameraPosition: camera.position)
        drive.run(&controller, camera: &camera, input: CameraInput(), steps: 600)

        // Under water a still swimmer keeps its depth; nothing lifts it.
        #expect(controller.isSwimming)
        #expect(abs(controller.feetPosition.z + 120) < 0.5)
    }

    /// Gravity gives one step of sinking and never adds up, so the swimmer does not bob.
    @Test
    func aStillSwimmerAboveTheLineSinksSlowlyToIt() {
        let drive = SwimDrive()
        let rest = SwimRule.restingFeetHeight(surface: 0, bodyHeight: PlayerCapsule.standard.height)
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, rest - 1))
        var controller = WalkController(cameraPosition: camera.position)
        drive.look(pitch: Float.pi / 3)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 60)
        let start = controller.feetPosition.z
        #expect(abs(start - rest) < 1.5)
        for _ in 0 ..< 240 {
            let before = controller.feetPosition.z
            drive.run(&controller, camera: &camera, input: CameraInput(), steps: 1)
            #expect(before - controller.feetPosition.z < 0.06)
        }
        #expect(controller.isSwimming)
        #expect(abs(controller.feetPosition.z - rest) < 0.1)
    }

    /// Sneak does not dive, and a jump under the line is dropped, not kept.
    @Test
    func noKeySwimsUpOrDown() {
        let drive = SwimDrive()
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -200))
        var controller = WalkController(cameraPosition: camera.position)
        var keys = CameraInput(dt: WalkController.fixedTimeStep)
        keys.sneak = true
        keys.jump = true
        drive.run(&controller, camera: &camera, input: keys, steps: 120)
        #expect(controller.isSwimming)
        #expect(controller.feetPosition.z == -200)
    }

    /// A swim clip's own motion turns by the look pitch as the input does, after the lean of
    /// a race that tilts.
    @Test
    func aSwimClipsMotionTurnsByThePitch() {
        let drive = SwimDrive()
        drive.look(pitch: -Float.pi / 6)
        var state = LocomotionStepState(
            feetPosition: SIMD3(0, 0, -200), verticalVelocity: 0, isGrounded: false, yaw: 0, dt: 1
        )
        var plan = LocomotionStepPlan()
        plan.swimSurfaceHeight = 0
        plan.horizontalDisplacement = SIMD2(80, 0)
        plan.motionSource = .rootMotion
        var turned = plan
        drive.bridge.meetWater(&turned, water: nil, at: state)
        #expect(abs(turned.horizontalDisplacement.x - 69.28) < 0.01)
        #expect(abs(turned.swimVerticalVelocity + 40) < 0.01)

        state.noseUp = Float.pi / 6
        var level = plan
        drive.bridge.meetWater(&level, water: nil, at: state)
        #expect(abs(level.horizontalDisplacement.x - 80) < 0.01)
        #expect(abs(level.swimVerticalVelocity) < 0.01)
    }

    @Test
    func lookingDownDivesAndLookingUpComesBack() {
        let drive = SwimDrive()
        let rest = SwimRule.restingFeetHeight(surface: 0, bodyHeight: PlayerCapsule.standard.height)
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, rest))
        var controller = WalkController(cameraPosition: camera.position)
        drive.look(pitch: -Float.pi / 3)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 180)
        let dived = controller.feetPosition.z
        #expect(controller.isSwimming)
        #expect(dived < rest - 100)

        drive.look(pitch: Float.pi / 3)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 600)
        #expect(controller.isSwimming)
        #expect(controller.feetPosition.z > dived + 100)
        #expect(controller.feetPosition.z < rest + 5)
    }

    @Test
    func aSwimmerOverAShallowBedKeepsSwimmingForward() {
        // The bed is 10 units under the feet: inside the ground search, but the water is
        // still deeper than 0.7 of the body, so the swimmer keeps swimming at its depth.
        let drive = SwimDrive(ground: { _ in
            TerrainGroundSample(height: -135, normal: SIMD3(0, 0, 1))
        })
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(0, 0, -125))
        var controller = WalkController(cameraPosition: camera.position)
        var stopped = false
        for _ in 0 ..< 240 {
            drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 1)
            stopped = stopped || !controller.isSwimming
        }

        #expect(!stopped)
        #expect(controller.feetPosition.x > 200)
        #expect(controller.feetPosition.z < -89)
    }

    @Test
    func aSwimmerWalksOutOntoAShore() {
        let drive = SwimDrive(ground: SwimDrive.shore(degrees: 30))
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(-200, 0, -93))
        var controller = WalkController(cameraPosition: camera.position)
        var underTheBank = false
        var swam = false
        for _ in 0 ..< 360 {
            drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 1)
            swam = swam || controller.isSwimming
            let bank = drive.ground(SIMD2(controller.feetPosition.x, 0))?.height ?? 0
            underTheBank = underTheBank || controller.feetPosition.z < bank - 0.5
        }

        #expect(swam)
        #expect(!underTheBank)
        #expect(!controller.isSwimming)
        #expect(controller.isGrounded)
        #expect(controller.feetPosition.x > 250)
    }

    @Test
    func aShoreSteeperThan47DegreesKeepsTheSwimmerInTheWater() {
        let drive = SwimDrive(ground: SwimDrive.shore(degrees: 60))
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(-200, 0, -93))
        var controller = WalkController(cameraPosition: camera.position)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 360)

        #expect(controller.isSwimming)
        #expect(controller.feetPosition.z < -80)
    }

    @Test
    func aJumpAtTheSurfaceLiftsTheSwimmerOntoALowQuay() {
        // A quay whose top is 30 units above the water.
        let quay = DynamicBodyScene.box(center: SIMD3(300, 0, -485), half: SIMD3(270, 200, 515))
        let drive = SwimDrive(query: DynamicBodyScene.candidateQuery([quay]))
        let rest = SwimRule.restingFeetHeight(surface: 0, bodyHeight: PlayerCapsule.standard.height)
        var camera = CapsuleCollisionTests.camera(feet: SIMD3(-30, 0, rest + 1))
        var controller = WalkController(cameraPosition: camera.position)
        drive.look(pitch: Float.pi / 6)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 120)
        #expect(controller.isSwimming)
        #expect(controller.feetPosition.x < 30)

        // The press is dropped while a sprint is asked for.
        var jump = SwimDrive.forward
        jump.jump = true
        jump.sprint = true
        drive.rise(&controller, camera: &camera, above: rest)
        drive.run(&controller, camera: &camera, input: jump, steps: 1)
        #expect(controller.isSwimming)
        jump.sprint = false
        drive.rise(&controller, camera: &camera, above: rest)
        drive.run(&controller, camera: &camera, input: jump, steps: 1)
        #expect(!controller.isSwimming)
        drive.run(&controller, camera: &camera, input: SwimDrive.forward, steps: 120)

        #expect(!controller.isSwimming)
        #expect(controller.isGrounded)
        #expect(abs(controller.feetPosition.z - 30) < 0.5)
        #expect(controller.feetPosition.x > 60)
    }
}

/// The player's bridge over still water at height 0, on synthetic ground and meshes.
struct SwimDrive {
    static let forward = CameraInput(moveForward: 1, dt: WalkController.fixedTimeStep)

    let bridge: LocomotionBridge
    let ground: WalkController.GroundSampler
    let query: WalkController.CollisionQuery

    init(
        ground: @escaping WalkController.GroundSampler = { _ in
            TerrainGroundSample(height: -1000, normal: SIMD3(0, 0, 1))
        },
        query: @escaping WalkController.CollisionQuery = { _ in [] }
    ) {
        bridge = LocomotionBridge(configuration: .synthetic)
        bridge.sampleWater = { _ in WaterReading(surface: 0) }
        self.ground = ground
        self.query = query
    }

    init(
        bridge: LocomotionBridge,
        ground: @escaping WalkController.GroundSampler,
        query: @escaping WalkController.CollisionQuery = { _ in [] }
    ) {
        self.bridge = bridge
        self.ground = ground
        self.query = query
    }

    /// A lake bed 150 units under the surface, rising east of x = 0 at `degrees`.
    static func shore(degrees: Float) -> WalkController.GroundSampler {
        let rise = tanf(MatrixMath.radians(fromDegrees: degrees))
        let normal = simd_normalize(SIMD3<Float>(-rise, 0, 1))
        return { position in
            position.x < 0
                ? TerrainGroundSample(height: -150, normal: SIMD3(0, 0, 1))
                : TerrainGroundSample(height: -150 + position.x * rise, normal: normal)
        }
    }

    /// Turns the swimmer's look, positive up.
    func look(pitch: Float) {
        bridge.actorState.setCamera(position: .zero, forward: SIMD3(1, 0, 0), pitch: pitch)
    }

    /// Swims on until the feet are over the line, where a jump counts as at the surface.
    func rise(
        _ controller: inout WalkController, camera: inout FreeFlyCamera, above line: Float
    ) {
        for _ in 0 ..< 10 where controller.feetPosition.z < line + 0.1 {
            run(&controller, camera: &camera, input: Self.forward, steps: 1)
        }
    }

    func run(
        _ controller: inout WalkController,
        camera: inout FreeFlyCamera,
        input: CameraInput,
        steps: Int
    ) {
        var frame = input
        frame.dt = WalkController.fixedTimeStep
        for _ in 0 ..< steps {
            bridge.acceptFrame(frame)
            controller.update(
                camera: &camera,
                input: frame,
                sampleGround: ground,
                collisionQuery: query,
                plan: { bridge.plan($0) }
            )
        }
    }
}
