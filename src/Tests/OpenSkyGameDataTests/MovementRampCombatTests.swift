// In combat pathing each ramp time shrinks by its game setting multiplier.

import OpenSkyGameData
import Testing

struct MovementRampCombatTests {
    @Test func combatDividesEachTimeByItsMultiplier() {
        let ramp = MovementRamp(
            accelerationTime: 1,
            decelerationTime: 0.5,
            angularAccelerationTime: 2
        )
        let combat = ramp.inCombat(acceleration: 2, deceleration: 4, rotation: 0)
        #expect(combat.accelerationTime == 0.5)
        #expect(combat.decelerationTime == 0.125)
        #expect(combat.angularAccelerationTime == 2)
    }

    /// A race time of 0.0001 or less counts as 1 s, before combat divides it.
    @Test func aTimeNearZeroCountsAsOneSecond() {
        #expect(MovementRamp.seconds(0.0001) == 1)
        #expect(MovementRamp.seconds(0) == 1)
        #expect(MovementRamp.seconds(0.5) == 0.5)
        let still = MovementRamp(
            accelerationTime: 0,
            decelerationTime: 0,
            angularAccelerationTime: 0
        )
        #expect(still.inCombat(acceleration: 2, deceleration: 4, rotation: 0) == MovementRamp(
            accelerationTime: 0.5, decelerationTime: 0.25, angularAccelerationTime: 0
        ))
    }

    /// A time near 0 counts as 1 before the multiplier, so combat still halves it.
    @Test func aTimeNearZeroCountsAsOne() {
        let ramp = MovementRamp(
            accelerationTime: 0, decelerationTime: 0.0001, angularAccelerationTime: -0.0001
        )
        let combat = ramp.inCombat(acceleration: 2, deceleration: 2, rotation: 2)
        #expect(combat.accelerationTime == 0.5)
        #expect(combat.decelerationTime == 0.5)
        #expect(combat.angularAccelerationTime == 0.5)
        #expect(MovementRamp.seconds(4) == 4)
    }
}
