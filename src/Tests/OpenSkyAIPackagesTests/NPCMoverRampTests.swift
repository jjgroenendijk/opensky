// A race with movement ramps speeds up and turns over time instead of at once, and a
// tilting race leans toward the slope it stands on.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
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
        mover.updateTilt()
        let placed = mover.tilt
        #expect(placed.pitch != 0)
        #expect(placed.roll == 0)
        mover.controller.groundNormal = SIMD3(0, 0, 1)
        mover.updateTilt()
        #expect(abs(mover.tilt.pitch - placed.pitch * (1 - GroundTilt.approachShare)) < 1e-4)
    }

    @Test func aRaceThatDoesNotTiltStaysUpright() {
        var mover = Self.mover(toward: SIMD3(2000, 0, 0))
        mover.controller.groundNormal = simd_normalize(SIMD3<Float>(-0.3, 0, 1))
        mover.updateTilt()
        #expect(mover.tilt == GroundTilt())
    }
}
