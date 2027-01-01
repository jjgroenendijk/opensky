// A walking actor jumps across a navmesh ledge link, swims in deep water, and keeps
// the gait its package prefers, at a script's speed between walk and run, and at the
// speeds of the movement type its graph names.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
@testable import OpenSkyPhysics
import OpenSkyPlayer
@testable import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverTraversalTests {
    /// Heading pi/2 faces +x, along the paths, so walks start without a turn in place.
    static let facingPlusX = SIMD3<Float>(0, 0, .pi / 2)

    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)

    private static func mover(
        path: NavigationPath, gait: LocomotionGait? = nil, walkRunBlend: Float? = nil,
        rotation: SIMD3<Float> = facingPlusX
    ) -> NPCMover {
        var start = NPCMoveStart(
            actor: actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: rotation),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path, gait: gait
        )
        start.walkRunBlend = walkRunBlend
        return NPCMover(start: start)
    }

    /// The first step's plan; planning moves the mover's speed ramp, so it needs a copy.
    private static func plan(_ mover: NPCMover) -> NPCMoverStepPlan {
        var mover = mover
        return mover.stepPlan(frameTime: 0.05)
    }

    @Test func aPreferredGaitWinsOverTheLegLength() {
        let short = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        #expect(Self.plan(Self.mover(path: short)).gait == .walk)
        #expect(Self.plan(Self.mover(path: short, gait: .run)).gait == .run)
        let long = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(2000, 0, 0)], target: SIMD3(2000, 0, 0)
        )
        #expect(Self.plan(Self.mover(path: long, gait: .walk)).gait == .walk)
    }

    /// A blend of 0.25 is a quarter of the way from the walk speed to the run speed.
    @Test func aWalkRunBlendSetsASpeedBetweenWalkAndRun() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        let walk = PlayerMovementConfiguration.synthetic.walkSpeed.value
        let run = PlayerMovementConfiguration.synthetic.runSpeed.value
        let plan = Self.plan(Self.mover(path: path, gait: .walk, walkRunBlend: 0.25))
        #expect(abs(plan.speed - (walk + (run - walk) * 0.25)) < 1e-4)
        #expect(plan.gait == .walk)
        let full = Self.plan(Self.mover(path: path, gait: .run, walkRunBlend: 1))
        #expect(abs(full.speed - run) < 1e-4)
    }

    /// A blend below 0 takes its share off the walk speed.
    @Test func aNegativeBlendIsSlowerThanAWalk() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        let walk = PlayerMovementConfiguration.synthetic.walkSpeed.value
        let plan = Self.plan(Self.mover(path: path, gait: .walk, walkRunBlend: -0.5))
        #expect(abs(plan.speed - walk / 2) < 1e-4)
    }

    /// A horse's graph names `Horse_Default_MT`, so it walks at 125 and runs at 450,
    /// times its scale.
    @Test func theGraphsMovementTypeSetsTheSpeed() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        var mover = Self.mover(path: path, gait: .walk)
        mover.movementSpeeds = ActorMovementSpeeds(speeds: MovementType.Speeds(values: [
            100, 400, 100, 400, 125.11, 450, 108.08, 300, 1.57, 1.57, 4.71
        ]))
        #expect(abs(mover.stepPlan(frameTime: 0.05).speed - 125.11) < 1e-3)
        var start = NPCMoveStart(
            actor: Self.actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: Self.facingPlusX),
            scale: 2, capsule: .standard, configuration: .synthetic, path: path, gait: .run
        )
        start.walkRunBlend = nil
        var scaled = NPCMover(start: start)
        scaled.movementSpeeds = mover.movementSpeeds
        #expect(abs(scaled.stepPlan(frameTime: 0.05).speed - 900) < 1e-3)
    }

    /// Walk 100 and run 300: the running steps start at 200. A stand uses the walking steps.
    @Test func aWalkersStepsFollowItsSpeedBetweenWalkAndRun() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(2000, 0, 0)], target: SIMD3(2000, 0, 0)
        )
        var mover = Self.mover(path: path, gait: .run)
        mover.movementSpeeds = ActorMovementSpeeds(speeds: MovementType.Speeds(values: [
            100, 300, 100, 300, 100, 300, 100, 300, 1.57, 1.57, 4.71
        ]))
        let reads = NPCMover.WalkReads(owner: mover)
        #expect(reads.walkingDrive(speed: 199).footstepGait == .walk)
        #expect(reads.walkingDrive(speed: 200).footstepGait == .run)
        #expect(reads.stillDrive().footstepGait == .walk)
        mover.movementSpeeds.canRun = false
        #expect(NPCMover.WalkReads(owner: mover).stillDrive().footstepGait == .run)
    }

    /// Half forward and half right, with forward run 370 and right run 250, moves at 310.
    @Test func aMoveMixesTheDirectionalSpeedsByItsParts() throws {
        let speeds = try #require(MovementType.Speeds(values: [
            80, 250, 80, 250, 80, 370, 60, 200, 1.57, 3.14, 3.14
        ]))
        #expect(abs(speeds.speed(along: SIMD2(0.707, 0.707), running: true) - 310) < 0.01)
        #expect(speeds.speed(along: SIMD2(0, -1), running: true) == 200)
        #expect(speeds.speed(along: SIMD2(-1, 0), running: false) == 80)
        #expect(abs(speeds.directionShare(along: SIMD2(0, -1), running: false) - 0.75) < 1e-6)
        #expect(speeds.directionShare(along: .zero, running: true) == 1)
        #expect(abs(speeds.turnRate(walkRunBlend: 0.5) - 2.355) < 1e-4)
        var configuration = PlayerMovementConfiguration.synthetic
        configuration.walkingTypeSpeeds = speeds
        #expect(abs(configuration.directionShare(of: .run, along: SIMD2(1, 0)) - 250 / 370) < 1e-6)
        #expect(configuration.directionShare(of: .sprint, along: SIMD2(0, -1)) == 1)
    }

    /// A walking NPC turns at its movement type's rotate in place walk speed.
    @Test func aWalkTurnsAtTheMovementTypesRotateSpeed() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        var mover = Self.mover(path: path, gait: .walk, rotation: .zero)
        mover.movementSpeeds = ActorMovementSpeeds(speeds: MovementType.Speeds(values: [
            100, 400, 100, 400, 125, 450, 108, 300, 1.5, 3, 3
        ]))
        // The placement faces +Y, a quarter turn from the waypoint.
        #expect(abs(mover.stepPlan(frameTime: 0.1).yaw - (.pi / 2 - 0.15)) < 1e-4)
    }

    /// A script's share of the walk speed is its share of the walking turn too, down to none.
    @Test(arguments: [(Float(-0.5), Float(0.075)), (-1, 0)])
    func aShareOfTheWalkTurnsSlowerToo(blend: Float, turned: Float) {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        var mover = Self.mover(path: path, gait: .walk, walkRunBlend: blend, rotation: .zero)
        mover.movementSpeeds = ActorMovementSpeeds(speeds: MovementType.Speeds(values: [
            100, 400, 100, 400, 125, 450, 108, 300, 1.5, 3, 3
        ]))
        #expect(abs(mover.stepPlan(frameTime: 0.1).yaw - (.pi / 2 - turned)) < 1e-4)
    }

    /// A taller NPC walks faster by its height, on top of its reference scale.
    @Test func theHeightMultipliesTheSpeed() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        var start = NPCMoveStart(
            actor: Self.actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: Self.facingPlusX),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path, gait: .walk
        )
        start.heightScale = 1.1
        var tall = NPCMover(start: start)
        tall.movementSpeeds = ActorMovementSpeeds(speeds: MovementType.Speeds(values: [
            100, 400, 100, 400, 125.11, 450, 108.08, 300, 1.57, 1.57, 4.71
        ]))
        #expect(abs(tall.stepPlan(frameTime: 0.05).speed - 125.11 * 1.1) < 1e-3)
    }

    @Test func speedMultiplierWeightAndCannotRunChangeTheSpeed() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(1000, 0, 0)], target: SIMD3(1000, 0, 0)
        )
        var mover = Self.mover(path: path, gait: .run)
        let speeds = MovementType.Speeds(values: [
            100, 400, 100, 400, 125.11, 450, 108.08, 300, 1.57, 1.57, 4.71
        ])
        mover.movementSpeeds = ActorMovementSpeeds(speeds: speeds, multiplier: 1.2, runShare: 0.7)
        #expect(abs(mover.stepPlan(frameTime: 0.05).speed - 450 * 1.2 * 0.7) < 1e-3)
        mover.movementSpeeds.canRun = false
        let walking = mover.stepPlan(frameTime: 0.05)
        #expect(walking.gait == .walk)
        #expect(abs(walking.speed - 125.11 * 1.2) < 1e-3)
    }

    @Test func arcPeaksAboveTheHigherEndAndLands() {
        var hop = NPCLedgeHop(from: .zero, landing: SIMD3(100, 0, 64), speed: 200)
        hop.advance(by: hop.duration / 2)
        #expect(hop.feetPosition.z > 64)
        hop.advance(by: hop.duration)
        #expect(hop.isFinished)
        #expect(hop.feetPosition == SIMD3(100, 0, 64))
    }

    @Test func moverDropsDownALedgeAndWalksOn() {
        var path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(50, 0, 0), SIMD3(80, 0, -100), SIMD3(150, 0, -100)],
            target: SIMD3(150, 0, -100)
        )
        path.ledgeCrossings = [NavigationLedgeCrossing(waypointIndex: 0)]
        var mover = Self.mover(path: path)
        var world = NPCMovementRuntimeTests.world()
        world = NPCMovementWorld(
            sampleGround: { position in
                TerrainGroundSample(height: position.x < 65 ? 0 : -100, normal: SIMD3(0, 0, 1))
            },
            collisionQuery: world.collisionQuery, repath: world.repath,
            cellAt: world.cellAt
        )
        var hopped = false
        for _ in 0 ..< 200 where mover.state == .moving {
            _ = mover.advance(by: 0.05, world: world)
            hopped = hopped || mover.hop != nil
        }
        #expect(hopped)
        #expect(mover.state == .arrived)
        #expect(abs(mover.controller.feetPosition.z + 100) < 2)
    }

    @Test func moverSwimsInDeepWater() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(400, 0, 0)], target: SIMD3(400, 0, 0)
        )
        var mover = Self.mover(path: path)
        var world = NPCMovementRuntimeTests.world()
        world.sampleWater = { _ in WaterReading(surface: 200) }
        _ = mover.advance(by: 0.05, world: world)
        #expect(mover.isSwimming)
        _ = mover.advance(by: 0.05, world: world)
        #expect(mover.gait == .swim)
    }

    /// Under water a swimmer has no buoyancy: it rises only because it asks to, toward the
    /// swim-up point over the surface.
    @Test func aSwimmerUnderWaterRisesTowardAWaypointAboveIt() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(400, 0, 725)], target: SIMD3(400, 0, 725)
        )
        var mover = Self.mover(path: path)
        var world = NPCMovementRuntimeTests.world()
        world.sampleWater = { _ in WaterReading(surface: 700) }
        for _ in 0 ..< 20 {
            _ = mover.advance(by: 0.05, world: world)
        }
        #expect(mover.isSwimming)
        #expect(mover.controller.feetPosition.z > 20)
        #expect(NPCMover.WalkStep.swimRise(toward: 0, from: 10, speed: 80, dt: 0.05) == 0)
        #expect(NPCMover.WalkStep.swimRise(toward: 12, from: 10, speed: 80, dt: 0.05) == 40)
        #expect(NPCMover.WalkStep.swimRise(toward: 500, from: 10, speed: 80, dt: 0.05) == 80)
    }

    /// The water carries a water walker at its depth, and it swims only as deep as a swimmer.
    @Test(arguments: [(surface: Float(5), swims: false), (surface: 200, swims: true)])
    func aWaterWalkerWalksInWater(surface: Float, swims: Bool) {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(400, 0, 25)], target: SIMD3(400, 0, 25)
        )
        var mover = Self.mover(path: path)
        var world = NPCMovementRuntimeTests.world()
        world.sampleWater = { _ in WaterReading(surface: surface) }
        world.movementSpeeds = { _ in
            var speeds = ActorMovementSpeeds()
            speeds.walksOnWater = true
            return speeds
        }
        for _ in 0 ..< 10 {
            _ = mover.advance(by: 0.05, world: world)
        }
        #expect(mover.isSwimming == swims)
        #expect(mover.controller.isCarriedByWater)
        #expect((mover.gait == .swim) == swims)
        #expect(mover.controller.feetPosition.z < 5)
    }

    @Test func moverWadesInShallowWater() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(400, 0, 0)], target: SIMD3(400, 0, 0)
        )
        var mover = Self.mover(path: path)
        var world = NPCMovementRuntimeTests.world()
        world.sampleWater = { _ in WaterReading(surface: 40) }
        _ = mover.advance(by: 0.05, world: world)
        #expect(!mover.isSwimming)
        #expect(mover.gait != .swim)
    }
}
