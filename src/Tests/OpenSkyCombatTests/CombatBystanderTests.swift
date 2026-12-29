// A fighter whose package has the Ignore Combat flag stays in the fight and does nothing
// for it (docs/skyrim/combat/groups.md#ignore-combat).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import Testing

@MainActor
struct CombatBystanderTests {
    private static let foe = CombatLoopFixture.opponent

    private func fight() -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = CombatLoopFixture.session()
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 1)
        return (runtime, world)
    }

    @Test func itKeepsItsTargetWhileItsPackageGoesOn() {
        let (runtime, world) = fight()
        #expect(runtime.actsInFight(Self.foe))
        world.ignoringCombat = [Self.foe]
        CombatLoopFixture.run(runtime, seconds: 1)
        #expect(runtime.phase(of: Self.foe) == .standingBy)
        #expect(runtime.activity(of: Self.foe) == .fighting)
        #expect(runtime.combatTarget(of: Self.foe) == .player)
        #expect(runtime.state.isPlayerInCombat)
        #expect(!runtime.actsInFight(Self.foe))
        #expect(world.stopRequests.contains(Self.foe))
        #expect(world.packageResumes == [Self.foe], "its package goes on")
    }

    @Test func itDealsNoBlowsUntilTheFlagEnds() {
        let (runtime, world) = CombatLoopFixture.session()
        world.ignoringCombat = [Self.foe]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 3)
        #expect(runtime.phase(of: Self.foe) == .standingBy)
        #expect(world.damage.isEmpty)
        #expect(runtime.drawState(of: Self.foe) == .sheathed, "combat draws no weapon for it")

        world.ignoringCombat = []
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 3)
        #expect(runtime.actsInFight(Self.foe))
        #expect(!world.damage.isEmpty)
    }

    /// `GetCombatState` gives 2 while the group of a flagged actor searches.
    @Test func itSearchesAndGivesUpWithoutMoving() {
        let (runtime, world) = fight()
        world.ignoringCombat = [Self.foe]
        CombatLoopFixture.run(runtime, seconds: 1)
        world.awareness[Self.foe] = CombatAwareness(
            state: .suspicious, lastKnownPosition: SIMD3(120, 40, 0)
        )
        CombatLoopFixture.run(runtime, seconds: 0.1)
        #expect(runtime.activity(of: Self.foe) == .searching)
        let seconds = runtime.behaviors[Self.foe]?.settings.searchSeconds ?? 0
        CombatLoopFixture.run(runtime, seconds: seconds + 0.5)
        #expect(runtime.activity(of: Self.foe) == .notFighting)
        #expect(world.packageResumes == [Self.foe])
    }

    @Test func aHeldOutActorLeavesTheFight() {
        let (runtime, world) = fight()
        world.heldOut = [Self.foe]
        CombatLoopFixture.run(runtime, seconds: 1)
        #expect(runtime.phase(of: Self.foe) == .idle)
        #expect(!runtime.state.isPlayerInCombat)
    }
}
