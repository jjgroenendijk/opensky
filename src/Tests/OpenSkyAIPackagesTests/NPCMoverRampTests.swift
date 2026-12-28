// A race with movement ramps speeds up and turns over time instead of at once, and a
// tilting race leans toward the slope it stands on.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyNavigation
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCMoverRampTests {
    /// Heading pi/2 faces +x, along the paths, so walks start without a turn in place.
    static let facingPlusX = SIMD3<Float>(0, 0, .pi / 2)

    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 2)

    private static func mover(
        toward target: SIMD3<Float>, rotation: SIMD3<Float> = facingPlusX,
        tilt: SIMD2<Float> = .zero
    ) -> NPCMover {
        let path = NPCMovementRuntimeTests.path(waypoints: [target], target: target)
        var start = NPCMoveStart(
            actor: actor, formID: FormID(2),
            placement: PlacedReference.Placement(position: .zero, rotation: rotation),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path, gait: .walk
        )
        start.tilt = tilt
        return NPCMover(start: start)
    }

    private static let ramp = MovementRamp(
        accelerationTime: 1, decelerationTime: 1, angularAccelerationTime: 0.5
    )

    @Test func aRampedRaceSpeedsUpOverSeveralSteps() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.movementSpeeds.ramp = Self.ramp
        let walk = PlayerMovementConfiguration.synthetic.walkSpeed.value
        let first = mover.stepPlan(frameTime: 0.05)
        #expect(first.speed > 0 && first.speed < walk)
        var last = first
        for _ in 0 ..< 60 {
            last = mover.stepPlan(frameTime: 0.05)
        }
        #expect(last.speed > first.speed)
        #expect(abs(last.speed - walk) < 1)
    }

    /// Deceleration 200 with 100 units left gives sqrt(25 + 40000), about 200.
    @Test func theTopSpeedFallsTowardTheEndOfAPath() {
        #expect(abs(NPCPathEnd.topSpeed(distance: 100, deceleration: 200) - 200.06) < 0.01)
        #expect(NPCPathEnd.topSpeed(distance: 0, deceleration: 200) == 5)
    }

    /// A static walker slows before its end line, crosses it, and brakes until it stands.
    @Test func aStaticWalkerBrakesPastItsEndLine() {
        var start = NPCMovementRuntimeTests.start(
            actor: Self.actor, path: .through([SIMD3(150, 0, 0), SIMD3(300, 0, 0)])
        )
        start.followsStaticPath = true
        start.gait = .run
        var mover = NPCMover(start: start)
        var world = NPCMovementRuntimeTests.world()
        world.movementSpeeds = { _ in
            var speeds = ActorMovementSpeeds()
            speeds.ramp = Self.ramp
            return speeds
        }
        var fastest: Float = 0
        var braked = false
        for _ in 0 ..< 2000 where mover.state == .moving {
            _ = mover.advance(by: 1.0 / 60, world: world)
            fastest = max(fastest, mover.raceRamp.speed)
            braked = braked || mover.brakesAtEnd
        }
        #expect(mover.state == .arrived)
        #expect(mover.raceRamp.speed < NPCPathEnd.endSpeed)
        #expect(fastest > 50)
        #expect(braked)
        #expect(mover.controller.feetPosition.x >= 299)
        #expect(mover.controller.feetPosition.x < 320)
    }

    /// A navmesh walker slows before its end, and before a jump link on its way.
    @Test(arguments: [false, true])
    func aNavmeshWalkerSlowsBeforeItsEndAndALedge(hasLedge: Bool) {
        var path = NavigationPath.through([SIMD3(300, 0, 0), SIMD3(900, 0, 0)])
        if hasLedge {
            path.ledgeCrossings = [NavigationLedgeCrossing(waypointIndex: 0)]
        }
        var start = NPCMovementRuntimeTests.start(actor: Self.actor, path: path)
        start.gait = .run
        var mover = NPCMover(start: start)
        mover.movementSpeeds.ramp = Self.ramp
        mover.raceRamp.speed = 100
        mover.controller.reset(
            cameraPosition: SIMD3(280, 0, PlayerCapsule.standard.eyeHeight)
        )
        mover.follower.follow(SIMD3(280, 0, 0))
        let deceleration = mover.raceRamp.deceleration(Self.ramp, run: mover.speed(of: .run))
        let top = NPCPathEnd.topSpeed(distance: hasLedge ? 20 : 620, deceleration: deceleration)
        #expect(mover.speedAtPathEnd(10000) == top)
    }

    /// The speed a runner at 370 may keep at the start of an arc with a radius of 74.7.
    private static func runBeforeAnArc(
        turnSpeed: Float, isStraight: Bool = false
    ) -> (speed: Float, walk: Float) {
        var path = NavigationPath.through([SIMD3(158.6, 81, 0), SIMD3(241.4, 81, 0)])
        if !isStraight {
            path.slopes = [NavigationPathSlope(
                start: SIMD3(0.891, 0.455, 0) * 82.8, end: SIMD3(0.891, -0.455, 0) * 82.8
            )]
        }
        var start = NPCMovementRuntimeTests.start(actor: actor, path: path)
        start.gait = .run
        var mover = NPCMover(start: start)
        mover.movementSpeeds = ActorMovementSpeeds(speeds: MovementType.Speeds(values: [
            80, 370, 80, 370, 80, 370, 80, 370, turnSpeed, turnSpeed, turnSpeed
        ]))
        mover.movementSpeeds.ramp = ramp
        mover.raceRamp.speed = 370
        mover.follower.follow(SIMD3(158.6, 81, 0))
        return (mover.speedInBends(370), mover.speed(of: .walk))
    }

    /// A run turns at the full 2 radians a second: 74.7 units times 2 is about 149.
    @Test func aRunnerSlowsInABendButNotBelowMostOfItsWalk() {
        #expect(Self.runBeforeAnArc(turnSpeed: 2, isStraight: true).speed == 370)
        #expect(abs(Self.runBeforeAnArc(turnSpeed: 2).speed - 149.4) < 1)
        let slow = Self.runBeforeAnArc(turnSpeed: 0.2)
        #expect(slow.speed == slow.walk * 0.75)
    }

    /// The base rate is the run speed over the race's time, for a walk too.
    @Test(arguments: [Float(1), 4])
    func aStandingWalkerGainsTheRunSpeedOverTheRaceTime(time: Float) {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.movementSpeeds.ramp = MovementRamp(
            accelerationTime: time, decelerationTime: 1, angularAccelerationTime: 0.5
        )
        let run = PlayerMovementConfiguration.synthetic.runSpeed.value
        #expect(abs(mover.stepPlan(frameTime: 0.02).speed - run / time * 0.02) < 0.01)
    }

    @Test func aFighterThatSlowsDownBrakesAtTheHarderRate() {
        func speedAfterSlowing(hard: Bool) -> Float {
            var mover = Self.mover(toward: SIMD3(2000, 0, 0))
            mover.movementSpeeds.ramp = Self.ramp
            mover.movementSpeeds.brakingRamp = MovementRamp(
                accelerationTime: 1, decelerationTime: 0.1, angularAccelerationTime: 0.5
            )
            mover.preferredGait = .run
            for _ in 0 ..< 60 {
                _ = mover.stepPlan(frameTime: 0.05)
            }
            mover.preferredGait = .walk
            mover.brakesHard = hard
            return mover.stepPlan(frameTime: 0.02).speed
        }
        #expect(speedAfterSlowing(hard: true) < speedAfterSlowing(hard: false))
    }

    @Test func aRampedRaceTurnsTowardTheTargetOverTime() {
        // Heading 0 faces +y, so a target on +x needs a quarter turn.
        var mover = Self.mover(toward: SIMD3(2000, 0, 0), rotation: .zero)
        mover.movementSpeeds.ramp = Self.ramp
        let start = mover.yaw
        let first = mover.stepPlan(frameTime: 0.05)
        #expect(abs(first.yaw - start) > 0)
        #expect(abs(first.yaw) > 0.01)
        #expect(mover.raceRamp.turnController.rate != 0)
    }

    /// Each update moves min(1, 10 × frame time) of the way: a sixth at 60 frames a second.
    @Test func aTiltingRaceLeansPartOfTheWayEachUpdate() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.movementSpeeds.tiltsFrontBack = true
        mover.controller.groundNormal = simd_normalize(SIMD3<Float>(-0.3, 0, 1))
        mover.tiltHold.seconds = GroundTilt.holdSeconds
        mover.updateTilt(frameTime: 0.1, world: nil)
        let full = mover.tilt
        mover.tilt = GroundTilt()
        mover.updateTilt(frameTime: 1.0 / 60, world: nil)
        let placed = mover.tilt
        #expect(placed.pitch != 0)
        #expect(abs(placed.pitch - full.pitch / 6) < 1e-4)
        #expect(placed.roll == 0)
        mover.controller.groundNormal = SIMD3(0, 0, 1)
        mover.lastStep = NPCMoveStepReadout()
        mover.lastStep?.wanted = SIMD2(2, 0)
        mover.updateTilt(frameTime: 1.0 / 60, world: nil)
        #expect(abs(mover.tilt.pitch - placed.pitch * (1 - 1.0 / 6)) < 1e-4)
    }

    /// Ground that rises 20 degrees towards +x.
    private static let slopeUpEast = SIMD3<Float>(-sin(0.349), 0, cos(0.349))

    /// A horse facing east on a slope that rises ahead pitches its nose up about its own
    /// right axis. Its right side stays level: it does not roll onto its side.
    @Test func aHorseFacingEastOnASlopePitchesAndDoesNotRoll() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.movementSpeeds.tiltsFrontBack = true
        mover.controller.groundNormal = Self.slopeUpEast
        mover.tiltHold.seconds = GroundTilt.holdSeconds
        mover.updateTilt(frameTime: 0.1, world: nil)
        let transform = mover.transform
        #expect(transform.tilt.x < -0.3)
        #expect(transform.tilt.y == 0)
        #expect(abs(transform.rotation.z - .pi / 2) < 1e-4)
        let rotation = SIMD3(transform.tilt.x, transform.tilt.y, transform.rotation.z)
        let drawn = MatrixMath.actorPlacement(position: .zero, rotation: rotation, scale: 1)
        #expect((drawn * SIMD4<Float>(0, 1, 0, 0)).z > 0.3)
        #expect(abs((drawn * SIMD4<Float>(1, 0, 0, 0)).z) < 1e-5)
    }

    /// Each walk starts from where the last one rested. The tilt it held carries on, and
    /// the new walk does not add its tilt on top of it.
    @Test func aTiltDoesNotBuildUpAcrossWalks() {
        var held = SIMD2<Float>.zero
        var tilts: [Float] = []
        for _ in 0 ..< 10 {
            var mover = Self.mover(toward: SIMD3(2000, 0, 0), tilt: held)
            mover.movementSpeeds.tiltsFrontBack = true
            mover.controller.groundNormal = Self.slopeUpEast
            mover.tiltHold.seconds = GroundTilt.holdSeconds
            mover.updateTilt(frameTime: 0.1, world: nil)
            held = mover.transform.tilt
            tilts.append(held.x)
            #expect(mover.transform.rotation.x == 0)
        }
        let first = tilts[0]
        #expect(tilts.allSatisfy { abs($0 - first) < 1e-5 })
        #expect(abs(first) <= GroundTilt.limit)
    }

    /// The held tilt carries on, apart from the stored angles, which the walk keeps.
    @Test func aWalkStartsFromTheTiltItsActorHeld() {
        let stored = SIMD3<Float>(0.1, 0, .pi / 2)
        let mover = Self.mover(toward: SIMD3(2000, 0, 0), rotation: stored, tilt: SIMD2(-0.2, 0))
        #expect(mover.tilt == GroundTilt(pitch: -0.2, roll: 0))
        #expect(mover.transform.rotation == stored)
        #expect(mover.transform.tilt == SIMD2(-0.2, 0))
    }

    @Test func aRaceThatDoesNotTiltStaysUpright() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.controller.groundNormal = simd_normalize(SIMD3<Float>(-0.3, 0, 1))
        mover.updateTilt(frameTime: 1.0 / 60, world: nil)
        #expect(mover.tilt == GroundTilt())
    }
}
