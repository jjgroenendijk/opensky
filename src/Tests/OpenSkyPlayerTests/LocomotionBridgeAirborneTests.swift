// The locomotion bridge while the capsule is in the air.

@testable import OpenSkyBehavior
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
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

    /// A Nord of 1.03 jumps 78.3 units instead of 76, on land and out of the water.
    @Test(arguments: [nil, 89] as [Float?])
    func theJumpHeightGrowsWithTheScale(water: Float?) throws {
        func impulse(scale: Float) throws -> Float {
            let bridge = LocomotionBridge(configuration: .synthetic)
            bridge.sampleWater = { _ in water.map { WaterReading(surface: $0) } }
            bridge.actorScale = scale
            var state = Self.state()
            state.isGrounded = water == nil
            // Deep enough to start to swim, then high enough to jump out.
            state.feetPosition.z = -11
            _ = bridge.plan(state)
            state.feetPosition.z = 0
            bridge.acceptFrame(CameraInput(jump: true, dt: Self.step))
            return try #require(bridge.plan(state).jumpImpulse)
        }
        let ratio = try impulse(scale: 1.03) / impulse(scale: 1)
        #expect(abs(ratio * ratio - 1.03) < 1e-4)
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
