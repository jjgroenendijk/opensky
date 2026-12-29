// One actor's combat mind: breaking off, searching and giving up. The other
// half is `CombatBehaviorMachineTests`; shared literals are in
// `CombatBehaviorFixture`.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct CombatBehaviorRetreatTests {
    private typealias Fixture = CombatBehaviorFixture

    // MARK: - Fleeing

    private static func inputs(strength: Float) -> CombatBehaviorInputs {
        var inputs = Fixture.inputs()
        inputs.temperament = CombatTemperament(confidence: 2, strengthRatio: strength)
        return inputs
    }

    @Test func aWeakSideBreaksOffAndGivesNoCommand() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Self.inputs(strength: 1))
        #expect(machine.isEngaged)

        let weak = machine.step(seconds: Fixture.step, inputs: Self.inputs(strength: 0.01))
        #expect(weak.phase == .fleeing)
        #expect(weak.command == nil, "the escape steps move it")
        // Still in the fight, which is what keeps the combat music playing.
        #expect(machine.isEngaged)
    }

    @Test func lowHealthAloneBreaksNobodyOff() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 2, inputs: Fixture.inputs(healthFraction: 0.01))
        #expect(machine.isEngaged)
        #expect(machine.phase != .fleeing)
    }

    @Test func aFleeingActorFightsAgainOnceItsSideIsStrongEnough() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Self.inputs(strength: 1))
        Fixture.run(&machine, seconds: 1, inputs: Self.inputs(strength: 0.01))
        #expect(machine.phase == .fleeing)
        let brave = machine.step(seconds: Fixture.step, inputs: Self.inputs(strength: 1))
        #expect(brave.phase == .approaching)
    }

    // MARK: - Losing the target, searching and giving up

    private static var searching: CombatBehaviorInputs {
        var inputs = Fixture.inputs(state: .unaware)
        inputs.isSearching = true
        return inputs
    }

    @Test func theActorSearchesWithItsGroup() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Fixture.inputs())

        let lost = machine.step(seconds: Fixture.step, inputs: Self.searching)
        #expect(lost.startedSearch)
        #expect(lost.phase == .searching)
        #expect(lost.command == nil, "the group's search moves it")
        #expect(machine.searchCount == 1)
        // Searching is still being in the fight.
        #expect(machine.isEngaged)
    }

    /// The group decides when the search ends, so the actor has no timer of its own.
    @Test func theSearchLastsAsLongAsTheGroupSearches() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Fixture.inputs())
        let steps = Fixture.run(&machine, seconds: 60, inputs: Self.searching)
        #expect(!steps.contains { $0.endedPursuit })
        #expect(machine.phase == .searching)
        #expect(machine.searchCount == 1)
    }

    @Test func findingTheTargetAgainMidSearchResumesTheChase() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Fixture.inputs())
        Fixture.run(&machine, seconds: Fixture.step, inputs: Self.searching)
        #expect(machine.phase == .searching)

        let found = machine.step(seconds: Fixture.step, inputs: Fixture.inputs(distance: 4000))
        #expect(found.phase == .approaching)
        #expect(found.command == .approach(SIMD3(0, 0, 0)))
    }

    @Test func aDeadTargetEndsThePursuit() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Fixture.inputs())

        let dead = machine.step(seconds: Fixture.step, inputs: Fixture.inputs(isTargetAlive: false))
        #expect(dead.endedPursuit)
        #expect(!machine.isEngaged)
    }

    @Test func aFightAfterTheLastOneEndedIsASecondFight() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Fixture.inputs())
        machine.park()

        let again = machine.step(seconds: Fixture.step, inputs: Fixture.inputs())
        #expect(again.startedFight)
        #expect(machine.fightCount == 2)
    }

    // MARK: - Determinism

    @Test func twoMachinesWithTheSameSeedFightIdentically() {
        var first = Fixture.machine()
        var second = Fixture.machine()
        let steps = Fixture.run(&first, seconds: 20, inputs: Fixture.inputs())
        let other = Fixture.run(&second, seconds: 20, inputs: Fixture.inputs())
        #expect(steps == other)
        #expect(first == second)
    }

    @Test func twoMachinesWithDifferentSeedsDoNotBlockInLockstep() {
        // The seeds are the two the first two generated references produce, so
        // this is the real spread rather than an arbitrary pair.
        var first = CombatBehaviorMachine(
            settings: Fixture.settings, seed: CombatBehaviorSeed.seed(for: .generated(1))
        )
        var second = CombatBehaviorMachine(
            settings: Fixture.settings, seed: CombatBehaviorSeed.seed(for: .generated(2))
        )
        Fixture.run(&first, seconds: 30, inputs: Fixture.inputs())
        Fixture.run(&second, seconds: 30, inputs: Fixture.inputs())
        #expect(first.blockCount != second.blockCount)
    }

    @Test func theSeedIsStableAcrossProcessesRatherThanHashed() {
        // Spelled out rather than compared to itself: a `hashValue`-derived
        // seed would pass a same-process comparison and still differ between
        // two runs of the suite.
        #expect(CombatBehaviorSeed.seed(for: .player) == 17_106_172_437_061_548_856)
    }

    @Test func aZeroOrNonFiniteStepAdvancesNothing() {
        var machine = Fixture.machine()
        #expect(machine.step(seconds: 0, inputs: Fixture.inputs()).phase == .idle)
        #expect(machine.step(seconds: -1, inputs: Fixture.inputs()).phase == .idle)
        #expect(machine.step(seconds: .nan, inputs: Fixture.inputs()).phase == .idle)
        #expect(machine.fightCount == 0)
    }

    @Test func parkingEndsTheFightWithoutLosingTheCounts() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 4, inputs: Fixture.inputs())
        let attacks = machine.attackCount
        #expect(attacks > 0)

        machine.park()

        #expect(machine.phase == .idle)
        #expect(machine.attackCount == attacks)
    }
}
