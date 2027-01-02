// Locomotion bridge on synthetic graphs and terrain: gait speeds, jump arc,
// sneak, swim, blocked motion, and paused frames. The graph uses the vanilla
// census names; `LocomotionBridgeRealDataTests` drives the real one.

@testable import OpenSkyBehavior
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

struct LocomotionBridgeTests {
    // MARK: - Gaits

    @Test
    func gaitSpeedsSeparateWalkRunSprintAndSneak() {
        let configuration = PlayerMovementConfiguration.synthetic
        let bridge = LocomotionBridge(configuration: configuration)
        #expect(bridge.speed(of: .walk) == configuration.walkSpeed.value)
        #expect(bridge.speed(of: .run) == configuration.runSpeed.value)
        #expect(bridge.speed(of: .sprint) == configuration.sprintSpeed.value)
        #expect(bridge.speed(of: .sneak) == configuration.sneakSpeed.value)
        #expect(bridge.speed(of: .swim) == configuration.swimSpeed.value)
    }

    @Test
    func plannedDisplacementScalesWithTheResolvedGait() {
        let walk = Self.distanceForward(sprint: false, run: false, sneak: false)
        let run = Self.distanceForward(sprint: false, run: true, sneak: false)
        let sprint = Self.distanceForward(sprint: true, run: true, sneak: false)
        let sneak = Self.distanceForward(sprint: true, run: true, sneak: true)
        #expect(walk < run)
        #expect(run < sprint)
        // Sneak outranks both, so holding every key still crouches.
        #expect(sneak < walk)
    }

    @Test
    func standingStillPlansNoDisplacement() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        let plan = bridge.plan(Self.state())
        #expect(plan.horizontalDisplacement == SIMD2<Float>())
        #expect(plan.motionSource == .idle)
    }

    @Test
    func aSeatedStepMovesTheStatusFeetWithTheSeat() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.intent = LocomotionIntent(moveForward: 1)
        _ = bridge.plan(Self.state())
        let seat = SIMD3<Float>(4000, -2000, 300)
        bridge.advanceSeated(deltaTime: WalkController.fixedTimeStep, feet: seat)
        #expect(bridge.status.feetPosition == seat)
        #expect(bridge.status.lastPlan == .still)
        // A paused seated frame still reports where the seat is.
        bridge.advanceSeated(deltaTime: 0, feet: seat + SIMD3(1, 0, 0))
        #expect(bridge.status.feetPosition == seat + SIMD3(1, 0, 0))
    }

    /// On a slow device the opening seats the player before its graph has loaded.
    @Test(arguments: [nil, "SeatC"])
    func aSeatIdleWaitsForTheGraph(state: String?) {
        let bridge = LocomotionBridge(configuration: .synthetic)
        let idle = LocomotionGraphNames.moveStart
        bridge.playIdle(idle, state: state)
        bridge.advanceSeated(deltaTime: Self.step, feet: .zero)
        #expect(bridge.status.raisedEvents.isEmpty)

        bridge.attach(graph: Self.graph())
        bridge.advanceSeated(deltaTime: Self.step, feet: .zero)
        #expect(bridge.status.raisedEvents == [idle])
    }

    // MARK: - Zero dt

    @Test
    func zeroDeltaTimeAdvancesNothingAndFiresNothing() {
        let graph = Self.graph()
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        bridge.intent = LocomotionIntent(moveForward: 1, jump: true)

        let plan = bridge.plan(Self.state(dt: 0))

        #expect(plan == .still)
        #expect(bridge.status.graphUpdates == 0)
        #expect(bridge.status.raisedEvents.isEmpty)
        #expect(bridge.status.boundVariables.isEmpty)
        #expect(graph.variable(named: LocomotionGraphNames.speed) == .real(0))
    }

    @Test
    func aPausedFrameLeavesTheCapsuleWhereItWas() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let bridge = LocomotionBridge(configuration: .synthetic)
        Self.settle(&controller, camera: &camera, bridge: bridge)
        let before = controller.feetPosition

        bridge.acceptFrame(CameraInput(moveForward: 1, dt: 0))
        controller.update(
            camera: &camera,
            input: CameraInput(moveForward: 1, dt: 0),
            sampleGround: Self.flatGround,
            plan: { bridge.plan($0) }
        )

        #expect(controller.feetPosition == before)
    }

    // MARK: - Graph writes

    /// Facing +X: a move to the right is a quarter turn clockwise, to the left three quarters.
    @Test
    func directionIsTheFractionOfATurnClockwiseFromFacing() {
        #expect(LocomotionBridge.graphDirection(of: SIMD2(1, 0), yaw: 0) == 0)
        #expect(abs(LocomotionBridge.graphDirection(of: SIMD2(0, -1), yaw: 0) - 0.25) < 1e-6)
        #expect(abs(LocomotionBridge.graphDirection(of: SIMD2(0, 1), yaw: 0) - 0.75) < 1e-6)
        #expect(abs(LocomotionBridge.graphDirection(of: SIMD2(-1, 0), yaw: 0) - 0.5) < 1e-6)
    }

    @Test
    func writesTheCensusVariablesAndReportsUnknownOnes() {
        let graph = Self.graph()
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        bridge.intent = LocomotionIntent(moveForward: 1, run: true)

        _ = bridge.plan(Self.state())

        #expect(
            graph.variable(named: LocomotionGraphNames.speed)
                == .real(PlayerMovementConfiguration.synthetic.runSpeed.value)
        )
        #expect(graph.variable(named: LocomotionGraphNames.direction) == .real(0))
        #expect(bridge.status.boundVariables.contains(LocomotionGraphNames.speed))
        // The synthetic graph deliberately declares no `SpeedWalk`, so the
        // bridge must report it rather than dropping the write silently.
        #expect(bridge.status.missingVariables.contains(LocomotionGraphNames.speedWalk))
        #expect(bridge.status.graphUpdates == 1)
    }

    @Test
    func raisesMoveStartOnceAndMoveStopOnRelease() {
        let graph = Self.graph()
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        bridge.intent = LocomotionIntent(moveForward: 1)
        _ = bridge.plan(Self.state())
        _ = bridge.plan(Self.state())
        #expect(Self.raised(bridge, LocomotionGraphNames.moveStart) == 1)

        bridge.intent = .still
        _ = bridge.plan(Self.state())
        #expect(Self.raised(bridge, LocomotionGraphNames.moveStop) == 1)
    }

    @Test
    func sneakToggleRaisesOneStartAndOneStop() {
        let graph = Self.graph()
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        bridge.intent = LocomotionIntent(sneak: true)
        _ = bridge.plan(Self.state())
        _ = bridge.plan(Self.state())
        #expect(Self.raised(bridge, LocomotionGraphNames.sneakStart) == 1)
        #expect(graph.variable(named: LocomotionGraphNames.isSneaking) == .bool(true))

        bridge.intent = .still
        _ = bridge.plan(Self.state())
        #expect(Self.raised(bridge, LocomotionGraphNames.sneakStop) == 1)
        #expect(graph.variable(named: LocomotionGraphNames.isSneaking) == .bool(false))
    }

    /// Without either flag the game moves the player, even when the clip carries travel.
    @Test(arguments: [false, true])
    func theGameMovesThePlayerWhileNoFlagIsSet(extracted: Bool) throws {
        let bridge = try LocomotionBridge(
            configuration: .synthetic, graph: Self.rampGraph(carriesExtractedMotion: extracted)
        )
        bridge.intent = LocomotionIntent(moveForward: 1)
        for _ in 0 ..< 4 {
            let plan = bridge.plan(Self.state())
            #expect(plan.motionSource == .configuredSpeed)
            #expect(
                abs(
                    simd_length(plan.horizontalDisplacement)
                        - PlayerMovementConfiguration.synthetic.walkSpeed.value * Self.step
                ) < 1e-4
            )
        }
        #expect(bridge.status.rootMotionDistance == 0)
    }

    // MARK: - Jump

    @Test
    func jumpLeavesTheGroundRisesAndLandsWithOneLandEvent() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let graph = Self.graph()
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        Self.settle(&controller, camera: &camera, bridge: bridge)
        #expect(controller.isGrounded)

        bridge.acceptFrame(CameraInput(jump: true, dt: Self.step))
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        #expect(!controller.isGrounded)
        #expect(controller.verticalVelocity > 0)
        #expect(Self.raised(bridge, LocomotionGraphNames.jumpStart) == 1)

        var apex: Float = 0
        for _ in 0 ..< 240 {
            Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
            apex = max(apex, controller.feetPosition.z)
            if controller.isGrounded, apex > 0 {
                break
            }
        }
        #expect(controller.isGrounded)
        // The takeoff speed is derived from a jump height, so the arc has to
        // reach roughly that height and come back.
        #expect(apex > 60)
        #expect(abs(controller.feetPosition.z) < 1e-3)
        // One more step, because the controller resolves the landing and the
        // bridge is told about it on the step after: the grounded flag a step
        // plans against is the one the previous step left behind.
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        #expect(Self.raised(bridge, LocomotionGraphNames.jumpLand) == 1)
    }

    @Test
    func aSecondJumpNeedsTheGroundBack() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let bridge = LocomotionBridge(configuration: .synthetic, graph: Self.graph())
        Self.settle(&controller, camera: &camera, bridge: bridge)

        bridge.acceptFrame(CameraInput(jump: true, dt: Self.step))
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        let afterFirst = controller.verticalVelocity
        bridge.acceptFrame(CameraInput(jump: true, dt: Self.step))
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)

        #expect(controller.verticalVelocity < afterFirst)
        #expect(Self.raised(bridge, LocomotionGraphNames.jumpStart) == 1)
    }

    // MARK: - Swim

    @Test
    func swimStartsBelowTheThresholdAndStopsAboveIt() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let graph = Self.graph()
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        var surface: Float = 0
        bridge.sampleWater = { _ in WaterReading(surface: surface) }
        Self.settle(&controller, camera: &camera, bridge: bridge)
        #expect(!controller.isSwimming)

        // A 300-unit-deep column over the ground plane: deeper than the enter
        // threshold, and deep enough that floating leaves the capsule above the
        // ground rather than inside it.
        surface = 300
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 4)
        #expect(controller.isSwimming)
        #expect(Self.raised(bridge, LocomotionGraphNames.swimStart) == 1)
        // Under water a still swimmer keeps its depth instead of sinking under gravity.
        let depth = controller.feetPosition.z
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 600)
        #expect(abs(controller.feetPosition.z - depth) < 1)
        #expect(controller.verticalVelocity == 0)

        surface = 0
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        #expect(!controller.isSwimming)
        #expect(Self.raised(bridge, LocomotionGraphNames.swimStop) == 1)
        // Gravity has the capsule again: it falls back to the ground plane.
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 240)
        #expect(controller.isGrounded)
        #expect(abs(controller.feetPosition.z) < 1e-3)
    }

    @Test
    func swimmingHoldsDepthWithNoVerticalInput() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.sampleWater = { _ in WaterReading(surface: 200) }
        let plan = bridge.plan(Self.state())
        #expect(plan.isSwimming)
        #expect(plan.swimVerticalVelocity == 0)
        #expect(plan.swimSurfaceHeight == 200)
    }

    // MARK: - Collision

    @Test
    func blockedRootMotionDoesNotAccumulateThroughTheWall() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let bridge = LocomotionBridge(configuration: .synthetic)
        Self.settle(&controller, camera: &camera, bridge: bridge)

        let wall = Self.wall(atX: 200)
        for _ in 0 ..< 240 {
            bridge.acceptFrame(CameraInput(moveForward: 1, dt: Self.step))
            controller.update(
                camera: &camera,
                input: CameraInput(moveForward: 1, dt: Self.step),
                sampleGround: Self.flatGround,
                collisionQuery: { _ in [wall] },
                plan: { bridge.plan($0) }
            )
        }

        // Two seconds of walking into a wall 200 units away: the capsule stops
        // at its radius from the face and never integrates past it.
        #expect(controller.feetPosition.x <= 200 - PlayerCapsule.standard.radius + 0.5)
        #expect(controller.feetPosition.x > 100)
    }
}

extension LocomotionBridgeTests {
    /// While the graph sets one of the flags, the clip moves the player, and one without
    /// travel keeps it in place.
    @Test(arguments: [GraphMotionDrive.animationDriven, GraphMotionDrive.allowRotation])
    func aClipThatDrivesThePlayerMovesTheCapsule(flag: String) throws {
        let inPlace = try LocomotionBridge(
            configuration: .synthetic,
            graph: Self.rampGraph(carriesExtractedMotion: false, drivenBy: flag)
        )
        inPlace.intent = LocomotionIntent(moveForward: 1)
        let still = inPlace.plan(Self.state())
        #expect(still.motionSource == .rootMotion)
        #expect(still.horizontalDisplacement == .zero)
        let bridge = try LocomotionBridge(
            configuration: .synthetic,
            graph: Self.rampGraph(carriesExtractedMotion: true, drivenBy: flag)
        )
        bridge.intent = LocomotionIntent(moveForward: 1)
        let plan = bridge.plan(Self.state())
        #expect(plan.motionSource == .rootMotion)
        #expect(
            abs(simd_length(plan.horizontalDisplacement) - Self.rampTravelPerStep) < 1e-3
        )
        #expect(bridge.status.configuredSpeedDistance == 0)
    }
}
