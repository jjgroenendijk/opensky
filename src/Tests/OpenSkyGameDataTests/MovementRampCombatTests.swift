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
}
