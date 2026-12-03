// Who may swim in a fight: the race's `0x40` and `0x800` flags.

import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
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

/// Who may enter water: walk, swim, and fly flags, the package, and the fight.
struct ActorWaterRuleTests {
    private static func access(
        _ race: Race.Flags, package: Bool = false, fighting: Bool = false
    ) -> NavigationWaterAccess {
        ActorWaterRule.access(
            race: race, packageAllowsSwimming: package, isFighting: fighting, isFleeing: false
        )
    }

    @Test func aRaceThatCannotWalkStaysInWater() {
        #expect(Self.access([.swims]) == .waterOnly)
    }

    @Test func aWalkerThatFliesMayEnterWater() {
        #expect(Self.access([.walks, .flies]) == .walksAndSwims)
    }

    @Test func aWalkingSwimmerNeedsItsPackageOutOfAFight() {
        #expect(Self.access([.walks, .swims]) == .landOnly)
        #expect(Self.access([.walks, .swims], package: true) == .walksAndSwims)
        #expect(Self.access([.walks], package: true) == .landOnly)
    }

    @Test func inAFightTheCombatRuleDecides() {
        #expect(Self.access([.walks, .swims], fighting: true) == .walksAndSwims)
        #expect(Self.access([.walks], package: true, fighting: true) == .landOnly)
    }
}
