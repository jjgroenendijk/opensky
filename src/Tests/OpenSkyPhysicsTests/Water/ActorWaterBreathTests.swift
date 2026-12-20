// The swim-up threshold, and the breath and gasp timers (docs/skyrim/world/walk-mode.md).

import OpenSkyPhysics
import Testing

struct ActorWaterBreathTests {
    private static func under(
        _ seconds: Float, keeps: Bool = false, surfaces: Bool = true
    ) -> ActorWaterStep {
        ActorWaterStep(
            isUnderWater: true, keepsBreath: keeps, depth: 300, swimSpeed: 120,
            mayStartSurfacing: surfaces, seconds: seconds
        )
    }

    private static let dry = ActorWaterStep(
        isUnderWater: false, keepsBreath: false, depth: 0, swimSpeed: 120,
        mayStartSurfacing: true, seconds: 1
    )

    @Test func theThresholdIsOneAndAHalfTimesTheSwimTimePlusOne() {
        #expect(ActorWaterBreath.surfacingThreshold(depth: 300, swimSpeed: 120) == 4.75)
        #expect(ActorWaterBreath.surfacingThreshold(depth: 300, swimSpeed: 0) == 1)
    }

    @Test func theBreathRunsDownStopsAtZeroAndRefillsAtOnce() {
        var breath = ActorWaterBreath(fullSeconds: 20)
        _ = breath.advance(Self.under(15, surfaces: false))
        #expect(breath.remainingSeconds == 5)
        _ = breath.advance(Self.under(10, surfaces: false))
        #expect(breath.remainingSeconds == 0)
        let reaction = breath.advance(Self.dry)
        #expect(breath.remainingSeconds == 20)
        #expect(reaction.gasps)
    }

    @Test func surfacingStartsOnceAndEndsWithAFullBreath() {
        var breath = ActorWaterBreath(fullSeconds: 20)
        #expect(!breath.advance(Self.under(15)).startsSurfacing)
        #expect(breath.advance(Self.under(1)).startsSurfacing)
        #expect(!breath.advance(Self.under(1)).startsSurfacing)
        #expect(breath.advance(Self.dry).endsSurfacing)
        #expect(!breath.isSurfacing)
    }

    @Test func waterBreathingOrASwimmingRaceNeverStartsIt() {
        var breath = ActorWaterBreath(fullSeconds: 20)
        #expect(!breath.advance(Self.under(19.5, keeps: true)).startsSurfacing)
        #expect(breath.remainingSeconds == 20)
        #expect(!breath.advance(Self.under(19.5, surfaces: false)).startsSurfacing)
    }

    @Test func aBreathPastZeroDoesNotStartIt() {
        var breath = ActorWaterBreath(fullSeconds: 20)
        #expect(!breath.advance(Self.under(25)).startsSurfacing)
    }
}
