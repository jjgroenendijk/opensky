// The race flags 2 `0x2` flee rule, with plain numbers. No game assets.

@testable import OpenSkyCombat
import Testing

struct RaceFleeRuleTests {
    /// Only Aggression 0 with Confidence 0 flees instead of fighting.
    @Test func onlyAnUnaggressiveCowardFleesInstead() {
        #expect(CombatTemperament.fleesInsteadOfFighting(aggression: 0, confidence: 0))
        #expect(!CombatTemperament.fleesInsteadOfFighting(aggression: 1, confidence: 0))
        #expect(!CombatTemperament.fleesInsteadOfFighting(aggression: 0, confidence: 2))
    }
}
