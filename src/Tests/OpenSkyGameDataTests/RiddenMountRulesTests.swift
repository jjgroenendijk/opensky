// The race flags 2 rules for a ridden mount. Rules: docs/skyrim/formats/race-data.md.

import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

struct RiddenMountRulesTests {
    @Test func aHorseOrARaceWithTheBitIsDrivenByItsRider() {
        #expect(RiddenMountRules.riderDrives(hasHorseKeyword: true, raceFlags: []))
        #expect(RiddenMountRules.riderDrives(
            hasHorseKeyword: false,
            raceFlags: .riddenMountSkipsAI
        ))
        #expect(!RiddenMountRules.riderDrives(hasHorseKeyword: false, raceFlags: []))
    }

    @Test func onlyARaceWithTheBitMayStartCombatWhileRidden() {
        var gate = RiddenMountCombatGate(
            hasHorseKeyword: false, raceFlags: .riddenMountMayFight, riderIsPlayer: true
        )
        #expect(gate.mayStartCombat)
        gate.riderGettingOff = true
        #expect(!gate.mayStartCombat, "never while the player gets off")
        gate.riderGettingOff = false
        gate.onFastTravelFlight = true
        #expect(!gate.mayStartCombat, "never on the fast-travel flight")
        gate.riderIsPlayer = false
        #expect(gate.mayStartCombat, "the player's own states do not hold another rider")
        gate.raceFlags = []
        #expect(!gate.mayStartCombat)
        gate.raceFlags = nil
        #expect(!gate.mayStartCombat, "a mount without a race is refused")
        let horse = RiddenMountCombatGate(
            hasHorseKeyword: true, raceFlags: .riddenMountMayFight, riderIsPlayer: false
        )
        #expect(!horse.mayStartCombat, "a ridden horse never starts combat")
    }
}
