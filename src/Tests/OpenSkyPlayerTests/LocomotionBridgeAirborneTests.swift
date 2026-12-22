// The locomotion bridge while the capsule is in the air.

@testable import OpenSkyBehavior
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

extension LocomotionBridgeTests {
    /// In the air the wanted velocity is the input at the ground speed, so a jump clip
    /// that carries travel does not slow the air control's target.
    @Test
    func inTheAirTheInputSpeedDrivesEvenAnExtractedMotionClip() throws {
        let bridge = try LocomotionBridge(
            configuration: .synthetic, graph: Self.rampGraph(carriesExtractedMotion: true)
        )
        bridge.intent = LocomotionIntent(moveForward: 1)
        var airborne = Self.state()
        airborne.isGrounded = false
        let plan = bridge.plan(airborne)
        #expect(plan.motionSource == .configuredSpeed)
        let walk = PlayerMovementConfiguration.synthetic.walkSpeed.value * Self.step
        #expect(abs(simd_length(plan.horizontalDisplacement) - walk) < 1e-4)
    }

    /// A sneaking player has the speeds of the sneak type, everyone else the default ones.
    @Test
    func theWalkAndRunSpeedsAreThoseOfThePresentType() {
        let configuration = PlayerMovementConfiguration.synthetic
        let bridge = LocomotionBridge(configuration: configuration)
        #expect(bridge.walkRunSpeeds.walk == configuration.walkSpeed.value)
        #expect(bridge.walkRunSpeeds.run == configuration.runSpeed.value)
        bridge.intent = LocomotionIntent(moveForward: 1, sneak: true)
        _ = bridge.plan(Self.state())
        #expect(bridge.walkRunSpeeds.run == configuration.sneakSpeed.value)
    }
}
