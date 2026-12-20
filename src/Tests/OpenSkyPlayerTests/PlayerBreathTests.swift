// The breath timer under water: 10 + 50 x 0.2 = 20 seconds of breath, then base health lost
// each second.

@testable import OpenSkyPlayer
import Testing

struct PlayerBreathTests {
    @Test func aLongDiveCostsHealthAfterTheBreathRunsOut() {
        var breath = PlayerBreath()
        let first = breath.advance(
            seconds: 16,
            submerged: true,
            keepsBreath: false,
            baseHealth: 100
        )
        #expect(first == 0)
        #expect(breath.remainingSeconds == 4)
        // Four seconds of breath left, then six seconds of 8% of 100 health a second.
        let second = breath.advance(
            seconds: 10,
            submerged: true,
            keepsBreath: false,
            baseHealth: 100
        )
        #expect(abs(second - 48) < 1e-4)
        #expect(breath.remainingSeconds == 0)
        #expect(PlayerLocomotionReadout.breathLine(breath).contains("drowning"))
    }

    @Test func waterBreathingAndSurfacingKeepTheBreathFull() {
        var breath = PlayerBreath()
        #expect(breath.advance(
            seconds: 60,
            submerged: true,
            keepsBreath: true,
            baseHealth: 100
        ) == 0)
        #expect(breath.remainingSeconds == 20)
        _ = breath.advance(seconds: 18, submerged: true, keepsBreath: false, baseHealth: 100)
        _ = breath.advance(
            seconds: 0.1,
            submerged: false,
            keepsBreath: false,
            baseHealth: 100
        )
        #expect(breath.remainingSeconds == 20)
        #expect(PlayerLocomotionReadout.breathLine(breath).contains("above water"))
    }

    /// The loss uses the whole-number base health (docs/skyrim/world/walk-mode.md#drowning).
    @Test func drowningUsesTheWholeNumberBaseHealth() {
        var breath = PlayerBreath()
        _ = breath.advance(seconds: 20, submerged: true, keepsBreath: false, baseHealth: 100.9)
        #expect(breath.isDrowning)
        let lost = breath.advance(
            seconds: 1,
            submerged: true,
            keepsBreath: false,
            baseHealth: 100.9
        )
        #expect(abs(lost - 8) < 1e-4)
    }

    @Test func theMultiplierAddsFiftyTimesItsValue() {
        var settings = BreathSettings()
        settings.baseSeconds = 5
        settings.multiplier = 1
        #expect(settings.breathSeconds == 55)
    }

    @Test func theHeadDecidesWhetherThePlayerIsUnderWater() {
        // A 128-unit body: the head goes under at 0.875, with the feet 112 units deep.
        #expect(PlayerBreath.isSubmerged(feetZ: -12, bodyHeight: 128, waterSurface: 100))
        #expect(!PlayerBreath.isSubmerged(feetZ: -11, bodyHeight: 128, waterSurface: 100))
        #expect(!PlayerBreath.isSubmerged(feetZ: 0, bodyHeight: 128, waterSurface: nil))
    }
}
