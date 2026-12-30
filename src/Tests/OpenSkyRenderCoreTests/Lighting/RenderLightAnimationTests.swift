// The flicker and the pulse of placed lights (docs/skyrim/formats/light-animation.md).

@testable import OpenSkyRenderCore
import simd
import Testing

struct RenderLightAnimationTests {
    /// `IceCandleLight01`: period 0.3333, intensity amplitude 0.2, movement amplitude 1.
    private static let iceCandle = RenderLightAnimation(
        kind: .pulse, reference: 1, speed: 1 / 3, intensityAmplitude: 0.2, movementAmplitude: 1
    )
    /// `Torch01`: period 0.667, intensity amplitude 0.5, movement amplitude 10.
    private static let torch = RenderLightAnimation(
        kind: .flicker, reference: 2, speed: 0.667, intensityAmplitude: 0.5, movementAmplitude: 10
    )

    private static func light(
        _ animation: RenderLightAnimation?, at position: SIMD3<Float> = .zero
    ) -> RenderPointLight {
        RenderPointLight(
            position: position, radius: 256, color: SIMD3(1, 0.5, 0.25), falloffExponent: 1,
            animation: animation
        )
    }

    @Test func thePulseOfAnIceCandleFollowsItsPhase() {
        let quarter = 1.5 * Float.pi
        let expected: [(Float, SIMD3<Float>)] = [
            (1, SIMD3(1, 0, 0)), (0.9, SIMD3(0, 1, 0)),
            (0.8, SIMD3(-1, 0, 0)), (0.9, SIMD3(0, -1, 0))
        ]
        var phases = RenderLightAnimation.startPhases(radius: 256)
        for (intensity, offset) in expected {
            let sample = Self.iceCandle.sample(phases)
            #expect(abs(sample.intensity - intensity) < 1e-3)
            #expect(simd_distance(sample.offset, offset) < 1e-3)
            phases = Self.iceCandle.advanced(phases, by: quarter, draws: .zero)
        }
        #expect(abs(phases.x - 2 * .pi) < 1e-3 || abs(phases.x) < 1e-3, "a full pulse")
    }

    @Test func theFlickerStaysInTheRangeOfTheFormula() {
        var phases = RenderLightAnimation.Phases.zero
        for step in 0 ..< 500 {
            let draw = Float(step % 10) / 10
            phases = Self.torch.advanced(phases, by: 0.016, draws: SIMD3(draw, 1 - draw, 0.5))
            let sample = Self.torch.sample(phases)
            #expect(sample.intensity > 0.699 && sample.intensity < 0.884)
            #expect(simd_reduce_max(abs(sample.offset)) <= 5)
        }
    }

    @Test func aFlickerStepLiesBetweenItsTwoLimits() {
        let low = Self.torch.advanced(.zero, by: 0.1, draws: .zero)
        let high = Self.torch.advanced(.zero, by: 0.1, draws: .one)
        #expect(simd_distance(low, 0.0667 * SIMD3(1.1, 1.2, 1.3)) < 1e-5)
        #expect(simd_distance(high, 0.0667 * SIMD3(13.1, 13.2, 19.3)) < 1e-5)
        let wrapped = Self.torch.advanced(SIMD3(repeating: 6.28), by: 0.1, draws: .zero)
        #expect(abs(wrapped.x - (6.28 + 0.0667 * 1.1 - 2 * .pi)) < 1e-4)
    }

    @Test func aSpeedOfZeroStandsStill() {
        let still = RenderLightAnimation(
            kind: .flicker, reference: 3, speed: .nan, intensityAmplitude: .nan,
            movementAmplitude: .infinity
        )
        #expect(still.advanced(.one, by: 1, draws: .one) == .one)
        #expect(still.sample(.one).intensity == 1)
        #expect(still.sample(.one).offset == .zero)
    }

    /// `MiddenTreoyBlueLightPulse` has intensity amplitude 5: its light goes below 0.
    @Test func aStrongPulseGoesBelowZeroAndTurnsWithItsReference() {
        var strong = RenderLightAnimation(
            kind: .pulse, reference: 4, speed: 1, intensityAmplitude: 5, movementAmplitude: 2
        )
        strong.placement = float4x4(diagonal: SIMD4(3, 3, 3, 1))
        let sample = strong.sample(SIMD3(.pi, 0, 0))
        #expect(abs(sample.intensity + 4) < 1e-4)
        #expect(simd_distance(sample.offset, SIMD3(-6, 0, 0)) < 1e-4)
    }

    @Test func aLightFarFromThePlayerHoldsItsLastState() {
        var state = LightAnimationState()
        let near = Self.light(Self.iceCandle)
        state.advance([near], by: 3, player: SIMD3(1023, 0, 0))
        let held = near.animated(by: state)
        #expect(held.color.x < 1)
        #expect(held.color.y == held.color.x / 2)
        state.advance([near], by: 3, player: SIMD3(1024, 0, 0))
        #expect(near.animated(by: state) == held)
        state.advance([near], by: 3, player: .zero)
        #expect(near.animated(by: state) != held)
    }

    @Test func aLightThatLeftTheSceneStartsAgain() {
        var state = LightAnimationState()
        let light = Self.light(Self.torch)
        let start = light.animated(by: state)
        state.advance([light, Self.light(nil)], by: 0.5, player: .zero)
        #expect(light.animated(by: state) != start)
        state.advance([], by: 0.5, player: .zero)
        #expect(light.animated(by: state) == start)
        #expect(light.animated(by: nil).position == light.position)
        #expect(light.animated(by: nil).color == light.color)
        #expect(Self.light(nil).animated(by: state).color == light.color)
    }

    @Test func theBrightnessOfAScriptTakesThePlaceOfTheRecordAndStopsTheFlicker() {
        var light = Self.light(Self.torch)
        light.recordBrightness = 0.5
        var state = LightAnimationState()
        state.advance([light], by: 0.5, player: .zero)
        let half = light.animated(by: state, brightness: 0.5)
        #expect(half.position == light.position)
        #expect(half.color == light.color)
        #expect(light.animated(by: state, brightness: 1).color == light.color * 2)
        #expect(light.animated(by: state, brightness: 0).color == .zero)
    }
}
