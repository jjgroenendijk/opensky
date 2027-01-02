@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct LocomotionBridgeVelocityTests {
    private static let step = WalkController.fixedTimeStep

    private static func speed(_ bridge: LocomotionBridge, steps: Int) -> Float {
        for _ in 1 ..< steps {
            _ = bridge.plan(LocomotionBridgeTests.state())
        }
        let plan = bridge.plan(LocomotionBridgeTests.state())
        return simd_length(plan.horizontalDisplacement) / step
    }

    @Test func thePlayerRampsInThirdPersonOnly() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.intent = LocomotionIntent(moveForward: 1, run: true)
        let full = Self.speed(bridge, steps: 1)
        #expect(full > 0)
        let late = LocomotionBridge(configuration: .synthetic)
        late.isThirdPerson = true
        late.intent = bridge.intent
        #expect(Self.speed(late, steps: 1) == 0)
        #expect(abs(Self.speed(late, steps: Int(0.5 / Self.step)) - full) < 0.1)
    }

    @Test func aMountUsesTheTimesOfItsRace() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.intent = LocomotionIntent(moveForward: 1, run: true)
        let full = Self.speed(bridge, steps: 1)
        let mount = LocomotionBridge(configuration: .synthetic)
        mount.isPlayerGraph = false
        mount.raceRamp = MovementRamp(
            accelerationTime: 1, decelerationTime: 0.5, angularAccelerationTime: 0.25
        )
        mount.intent = bridge.intent
        let half = Self.speed(mount, steps: Int((0.5 / Self.step).rounded()))
        #expect(abs(half - full / 2) < full * 0.03)
        _ = Self.speed(mount, steps: Int((0.6 / Self.step).rounded()))
        mount.intent = .still
        let braking = Self.speed(mount, steps: Int((0.25 / Self.step).rounded()))
        #expect(abs(braking - full / 2) < full * 0.03)
    }

    /// docs/skyrim/animation/locomotion-graph.md#falling-fast
    @Test(arguments: [(Float(-650), true), (-700, true), (-701, false)])
    func aFastFallStopsTheSprint(speed: Float, sprints: Bool) {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.intent = LocomotionIntent(moveForward: 1, run: true, sprint: true)
        var state = LocomotionBridgeTests.state()
        _ = bridge.plan(state)
        state.isGrounded = false
        state.verticalVelocity = speed
        _ = bridge.plan(state)
        #expect(bridge.isSprintSwitchedOn == sprints)
    }

    @Test func anOverEncumberedPlayerCannotSprint() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.isRunAllowed = false
        bridge.intent = LocomotionIntent(moveForward: 1, run: true, sprint: true)
        _ = bridge.plan(LocomotionBridgeTests.state())
        #expect(bridge.status.gait == .walk)
        #expect(!bridge.isSprintSwitchedOn)
    }

    @Test(arguments: [
        (1, 0, LocomotionAction.moveStart as LocomotionAction?),
        (0, 0, .turnRight), (0, 2, .turnLeft), (0, 1, nil)
    ])
    func anInstantStopGoesOn(locomotion: Int, turn: Int, action: LocomotionAction?) {
        #expect(
            LocomotionAction.afterInstantStop(locomotion: locomotion, turn: turn) == action
        )
        let bridge = LocomotionBridge(
            configuration: .synthetic,
            graph: LocomotionBridgeTests.graph(declaring: [
                BehaviorVariableSpec(ActorGraphNames.syncIdleLocomotion, .int32, Float(locomotion)),
                BehaviorVariableSpec(ActorGraphNames.syncTurnState, .int32, Float(turn))
            ])
        )
        bridge.idleStopped(isInstant: false)
        #expect(bridge.actionAfterStop == nil)
        bridge.idleStopped(isInstant: true)
        #expect(bridge.actionAfterStop == action)
        _ = bridge.plan(LocomotionBridgeTests.state())
        #expect(bridge.actionAfterStop == nil)
    }
}
