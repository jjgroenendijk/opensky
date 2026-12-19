// A race with movement ramps speeds up and turns over time instead of at once, and a
// tilting race leans toward the slope it stands on.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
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
        toward target: SIMD3<Float>, rotation: SIMD3<Float> = facingPlusX
    ) -> NPCMover {
        let path = NPCMovementRuntimeTests.path(waypoints: [target], target: target)
        return NPCMover(start: NPCMoveStart(
            actor: actor, formID: FormID(2),
            placement: PlacedReference.Placement(position: .zero, rotation: rotation),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path, gait: .walk
        ))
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

    @Test func aTiltingRaceLeansAtOnceWhenPlacedThenPartOfTheWay() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.movementSpeeds.tiltsFrontBack = true
        mover.controller.groundNormal = simd_normalize(SIMD3<Float>(-0.3, 0, 1))
        mover.updateTilt(frameTime: 1.0 / 60, world: nil)
        let placed = mover.tilt
        #expect(placed.pitch != 0)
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
        mover.updateTilt(frameTime: 1.0 / 60, world: nil)
        let rotation = mover.transform.rotation
        #expect(rotation.x < -0.3)
        #expect(rotation.y == 0)
        #expect(abs(rotation.z - .pi / 2) < 1e-4)
        let drawn = MatrixMath.actorPlacement(position: .zero, rotation: rotation, scale: 1)
        #expect((drawn * SIMD4<Float>(0, 1, 0, 0)).z > 0.3)
        #expect(abs((drawn * SIMD4<Float>(1, 0, 0, 0)).z) < 1e-5)
    }

    /// Each walk starts from where the last one rested. The tilt it held carries on, and
    /// the new walk does not add its tilt on top of it.
    @Test func aTiltDoesNotBuildUpAcrossWalks() {
        var rotation = Self.facingPlusX
        var tilts: [Float] = []
        for _ in 0 ..< 10 {
            var mover = Self.mover(toward: SIMD3(2000, 0, 0), rotation: rotation)
            mover.movementSpeeds.tiltsFrontBack = true
            mover.controller.groundNormal = Self.slopeUpEast
            mover.updateTilt(frameTime: 1.0 / 60, world: nil)
            rotation = mover.transform.rotation
            tilts.append(rotation.x)
        }
        let first = tilts[0]
        #expect(tilts.allSatisfy { abs($0 - first) < 1e-5 })
        #expect(abs(first) <= GroundTilt.limit)
    }

    @Test func aWalkStartsFromTheTiltItsActorHeld() {
        let held = SIMD3<Float>(-0.2, 0, .pi / 2)
        let mover = Self.mover(toward: SIMD3(2000, 0, 0), rotation: held)
        #expect(mover.tilt == GroundTilt(pitch: -0.2, roll: 0))
        #expect(mover.transform.rotation == held)
    }

    @Test func aRaceThatDoesNotTiltStaysUpright() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.controller.groundNormal = simd_normalize(SIMD3<Float>(-0.3, 0, 1))
        mover.updateTilt(frameTime: 1.0 / 60, world: nil)
        #expect(mover.tilt == GroundTilt())
    }
}
