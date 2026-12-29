// Which gait's footstep list a step uses: the flags first, then the place of the speed between
// walk and run (docs/skyrim/audio/footstep-sounds.md#the-gait-list).

@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct FootstepGaitTests {
    /// Left, right, forward, back walk and run, then the turn speeds.
    private static let speeds = MovementType.Speeds(values: [
        50, 150, 50, 150, 100, 300, 80, 80, 1.57, 3.14, 3.14
    ])

    @Test func thePlaceUsesTheSpeedsOfTheNearestDirection() {
        let movement = ActorMovementSpeeds(speeds: Self.speeds)
        #expect(movement.walkRunPlace(of: SIMD2(0, 200)) == 0.5)
        #expect(movement.walkRunPlace(of: SIMD2(0, 90)) == 0)
        #expect(movement.walkRunPlace(of: SIMD2(0, 600)) == 2)
        #expect(movement.walkRunPlace(of: SIMD2(-125, 60)) == 0.75, "a quarter to the left")
        #expect(movement.walkRunPlace(of: SIMD2(0, -10)) == 0.5, "no faster run backwards")
        #expect(movement.walkRunPlace(of: SIMD2(0, 400), scale: 2) == 0.5)
        #expect(ActorMovementSpeeds().walkRunPlace(of: SIMD2(0, 200)) == nil)
    }

    @Test func aFlagGaitWinsOverTheSpeed() {
        for gait in [LocomotionGait.swim, .sneak, .sprint] {
            #expect(gait.footsteps(walkRunPlace: 0) == gait)
        }
        #expect(LocomotionGait.run.footsteps(walkRunPlace: 0.49) == .walk)
        #expect(LocomotionGait.walk.footsteps(walkRunPlace: 0.5) == .run)
        #expect(LocomotionGait.run.footsteps(walkRunPlace: nil) == .walk)
    }

    /// A half pushed stick runs too slowly for the running steps, and an over-encumbered
    /// player uses them at a walk.
    @Test func thePlayersStepsFollowTheSpeed() {
        var configuration = PlayerMovementConfiguration.synthetic
        configuration.walkingTypeSpeeds = Self.speeds
        let bridge = LocomotionBridge(configuration: configuration)
        let gait = { (intent: LocomotionIntent) in
            bridge.intent = intent
            _ = bridge.plan(LocomotionStepState(
                feetPosition: .zero, verticalVelocity: 0, isGrounded: true, yaw: 0.7,
                dt: WalkController.fixedTimeStep
            ))
            return bridge.footstepGait
        }
        #expect(gait(LocomotionIntent(moveForward: 1, run: true)) == .run)
        #expect(gait(LocomotionIntent(moveForward: 0.5, run: true)) == .walk)
        #expect(gait(LocomotionIntent(moveForward: 1, run: true, sprint: true)) == .sprint)
        bridge.movement.canRun = false
        #expect(gait(LocomotionIntent(moveForward: 1)) == .run)
    }

    /// The larger of the two rotate-in-place speeds of the movement type.
    @Test func theTurnInPlaceUsesTheFasterSpeed() {
        var configuration = PlayerMovementConfiguration.synthetic
        configuration.walkingTypeSpeeds = nil
        #expect(LocomotionBridge(configuration: configuration).rotateInPlaceSpeed == nil)
        configuration.walkingTypeSpeeds = Self.speeds
        let bridge = LocomotionBridge(configuration: configuration)
        #expect(bridge.rotateInPlaceSpeed == 3.14)
    }
}
