// Who may swim in a fight: the race's `0x40` and `0x800` flags.

import OpenSkyAIPackages
import OpenSkyFormatsESM
import Testing

struct CombatSwimRuleTests {
    @Test func outOfAFightTheRuleSaysNothing() {
        #expect(CombatSwimRule.entersWater(race: [], isFighting: false, isFleeing: false) == nil)
    }

    @Test func inAFightTheSwimFlagsDecide() {
        let swimmer: Race.Flags = [.swims]
        let fleeSwimmer: Race.Flags = [.swims, .swimsOnlyWhenFleeing]
        #expect(CombatSwimRule.entersWater(race: [], isFighting: true, isFleeing: true) == false)
        #expect(
            CombatSwimRule.entersWater(race: swimmer, isFighting: true, isFleeing: false) == true
        )
        #expect(
            CombatSwimRule.entersWater(race: fleeSwimmer, isFighting: true, isFleeing: false)
                == false
        )
        #expect(
            CombatSwimRule.entersWater(race: fleeSwimmer, isFighting: true, isFleeing: true)
                == true
        )
    }
}
