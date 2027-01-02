// The combat loop from losing the player to going back to work: lose the
// player, search, give up, die, calm, crowds, music, caps, persistence, and
// determinism. Shared setup is in `CombatLoopFixture`.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct CombatLoopDisengageTests {
    private typealias Fixture = CombatLoopFixture

    // MARK: - Losing the player, searching, giving up

    @Test func losingThePlayerReadsAsSearching() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)

        world.awareness[Fixture.opponent] = CombatAwareness(
            state: .suspicious, lastKnownPosition: SIMD3(120, 40, 0)
        )
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.phase(of: Fixture.opponent) == .searching)
        #expect(runtime.activity(of: Fixture.opponent) == .searching)
        #expect(runtime.state.searchingCount == 1)
        #expect(runtime.state.isPlayerInCombat)
    }

    @Test func theSearchGivesUpAndHandsTheActorBackToItsPackage() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)

        Fixture.losePlayer(world)
        Fixture.run(runtime, seconds: 1.5)

        #expect(runtime.phase(of: Fixture.opponent) == .idle)
        #expect(runtime.activity(of: Fixture.opponent) == .notFighting)
        #expect(!runtime.state.isPlayerInCombat)
        #expect(world.packageResumes.contains(Fixture.opponent))
        // Still angry, which is why walking back into view starts it again.
        #expect(world.hostility[Fixture.opponent] == .hostile)
    }

    @Test func aGivenUpActorFightsAgainWhenItPerceivesThePlayerOnceMore() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        Fixture.losePlayer(world)
        Fixture.run(runtime, seconds: 1.5)
        #expect(!runtime.state.isPlayerInCombat)

        world.groups.records = [:]
        world.awareness[Fixture.opponent] = .detected(at: world.player.feet)
        // It looks round again a moment after its fight ended.
        Fixture.run(runtime, seconds: 2)

        #expect(runtime.state.isPlayerInCombat)
        #expect(runtime.behaviors[Fixture.opponent]?.fightCount == 2)
    }

    // MARK: - Death and calming

    @Test func aDeadOpponentStopsAttackingAndEndsCombat() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)
        #expect(runtime.incomingHitCount == 1)

        world.kill(Fixture.opponent)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds * 2)

        #expect(runtime.incomingHitCount == 1)
        #expect(!runtime.state.isPlayerInCombat)
        #expect(runtime.state.deadCount == 1)
    }

    @Test func calmingAnActorEndsItsFightAndReturnsItToItsPackage() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.state.isPlayerInCombat)

        runtime.setHostility(.neutral, on: Fixture.opponent)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)

        #expect(!runtime.state.isPlayerInCombat)
        #expect(runtime.incomingHitCount == 0)
        #expect(world.packageResumes.contains(Fixture.opponent))
    }

    // MARK: - Script control

    @Test func startCombatFightsWithoutWaitingToPerceiveAnything() {
        let (runtime, world) = Fixture.session()
        #expect(runtime.startCombat(Fixture.opponent, with: .player))
        #expect(world.hostility.isEmpty, "nobody changes how it feels")

        Fixture.run(runtime, seconds: Fixture.cycleSeconds)

        #expect(runtime.state.isPlayerInCombat)
        #expect(runtime.incomingHitCount == 1)
    }

    @Test func startCombatRefusesATargetThisEngineDoesNotSimulate() {
        let (runtime, world) = Fixture.session()
        #expect(!runtime.startCombat(Fixture.opponent, with: Fixture.second))
        #expect(world.hostility.isEmpty)
    }

    @Test func startCombatRefusesAnActorThatIsNotResident() {
        let (runtime, _) = Fixture.session()
        #expect(!runtime.startCombat(Fixture.second, with: .player))
    }

    @Test func startCombatRefusesAHelplessActorAndOneTheWaterHolds() {
        let (runtime, world) = Fixture.session()
        world.groups.helpless = [Fixture.opponent]
        #expect(!runtime.startCombat(Fixture.opponent, with: .player))
        world.groups.helpless = []
        world.groups.cutOffByWater = [Fixture.opponent]
        #expect(!runtime.startCombat(Fixture.opponent, with: .player))
        world.groups.cutOffByWater = []
        #expect(runtime.startCombat(Fixture.opponent, with: .player))
    }

    /// A guard on its way to an arrest fights the player only as an enemy or when aggressive.
    @Test func startCombatRefusesAGuardThatArrests() {
        let (runtime, world) = Fixture.session()
        world.groups.arresting = [Fixture.opponent]
        world.aggressions[Fixture.opponent] = 0
        #expect(!runtime.startCombat(Fixture.opponent, with: .player))
        world.aggressions[Fixture.opponent] = 1
        #expect(runtime.startCombat(Fixture.opponent, with: .player))

        let (second, enemies) = Fixture.session()
        enemies.groups.arresting = [Fixture.opponent]
        enemies.aggressions[Fixture.opponent] = 0
        enemies.reactions[Fixture.opponent] = .enemy
        #expect(second.startCombat(Fixture.opponent, with: .player))
    }

    @Test func stopCombatEndsTheFightAndLeavesHostilityAlone() {
        let (runtime, world) = Fixture.session()
        runtime.startCombat(Fixture.opponent, with: .player)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.state.isPlayerInCombat)

        #expect(runtime.stopCombat(Fixture.opponent))
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)

        #expect(!runtime.state.isPlayerInCombat)
        #expect(world.hostility.isEmpty)
        #expect(world.packageResumes.contains(Fixture.opponent))
    }

    @Test func stoppingAFightThatIsNotHappeningSaysSoRatherThanPretending() {
        let (runtime, _) = Fixture.session()
        #expect(!runtime.stopCombat(Fixture.opponent))
    }

    // MARK: - Crowds

    @Test func twentyOpponentsFightThePlayerAndNoMoreJoin() {
        let world = FakeCombatWorld()
        let keys = (1 ... CombatGroupBook.playerTargetLimit + 2)
            .map { ReferenceKey.generated(UInt64($0)) }
        world.actors = keys.enumerated().map { index, key in
            CombatActorObservation(
                key: key, feet: SIMD3(Float(index) * 10 + 30, 0, 0), name: "Opponent \(index)"
            )
        }
        let runtime = CombatLoopRuntime(settings: .synthetic, world: world)
        runtime.behaviorSettings = CombatBehaviorSettings(blockChance: 0)
        for key in keys {
            Fixture.engage(runtime, world, key)
        }

        Fixture.run(runtime, seconds: 1)

        #expect(runtime.state.engagedCount == CombatGroupBook.playerTargetLimit)
        #expect(runtime.phase(of: keys[0])?.isEngaged == true)
        #expect(runtime.phase(of: keys[keys.count - 1]) == nil)
    }

    // MARK: - Music

    @Test func combatMusicFollowsTheEdgeRatherThanEveryStep() {
        let (runtime, world) = Fixture.session()
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 4)
        #expect(world.musicChanges.isEmpty)

        Fixture.engage(runtime, world)
        // The music decides once a second.
        Fixture.run(runtime, seconds: 1)
        #expect(world.musicChanges == [true])

        runtime.setHostility(.neutral, on: Fixture.opponent)
        Fixture.run(runtime, seconds: 7)
        #expect(world.musicChanges == [true, false])
    }

    // MARK: - Bounds

    @Test func everyPopulationIsBroughtBackInsideItsCeiling() {
        let (runtime, world) = Fixture.session()
        runtime.tuning.limits = CombatTransientLimits(
            liveProjectiles: 1, stuckProjectiles: 1, activeRagdolls: 1, awakeBodies: 1
        )
        world.transients = CombatTransientCounts(
            liveProjectiles: 4, stuckProjectiles: 3, activeRagdolls: 2, awakeBodies: 9
        )

        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)

        #expect(world.trimRequests == 1)
        #expect(runtime.trimmedTransients == CombatTransientCounts(
            liveProjectiles: 3, stuckProjectiles: 2, activeRagdolls: 1, awakeBodies: 8
        ))
    }

    @Test func nothingOverTheCeilingCostsNoTrim() {
        let (runtime, world) = Fixture.session()
        world.transients = CombatTransientCounts(liveProjectiles: 1)
        Fixture.run(runtime, seconds: 1)
        #expect(world.trimRequests == 0)
    }

    // MARK: - Persistence

    @Test func savingDropsWhatAReloadCannotReproduceAndKeepsWhatItCan() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        // Until the swing starts rather than for a counted duration: the exact
        // step depends on how many the actor spent closing first.
        var steps = 0
        while runtime.phase(of: Fixture.opponent) != .windup, steps < 600 {
            runtime.advance(by: CombatLoopRuntime.fixedStepSeconds)
            steps += 1
        }
        #expect(runtime.phase(of: Fixture.opponent) == .windup)

        runtime.prepareForPersistence()

        #expect(world.despawnRequests == 1)
        #expect(runtime.phase(of: Fixture.opponent) == .idle)
        #expect(runtime.playerDamageFlash == 0)
        // Hostility is a component and survives, which is what makes a reloaded
        // fight still a fight.
        #expect(world.hostility[Fixture.opponent] == .hostile)
    }

    @Test func aReloadedFightResumesFromPerceptionRatherThanMidSwing() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        runtime.prepareForPersistence()

        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.phase(of: Fixture.opponent)?.isEngaged == true)
        #expect(runtime.behaviors[Fixture.opponent]?.attackCount == 0)
        #expect(runtime.state.isPlayerInCombat)
    }

    // MARK: - Determinism

    @Test func twoRunsOfTheSameLengthProduceTheSameFight() {
        let first = Fixture.session(blockChance: 0.35)
        let second = Fixture.session(blockChance: 0.35)
        Fixture.engage(first.runtime, first.world)
        Fixture.engage(second.runtime, second.world)

        Fixture.run(first.runtime, seconds: Fixture.cycleSeconds * 3)
        Fixture.run(second.runtime, seconds: Fixture.cycleSeconds * 3)

        #expect(first.runtime.state == second.runtime.state)
        #expect(first.runtime.behaviors == second.runtime.behaviors)
        #expect(first.runtime.incomingTrace == second.runtime.incomingTrace)
        #expect(first.world.damage == second.world.damage)
    }

    @Test func aZeroDeltaAdvancesNothing() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        #expect(runtime.advance(by: 0) == 0)
        #expect(runtime.advance(by: -1) == 0)
        #expect(runtime.advance(by: .nan) == 0)
        #expect(world.damage.isEmpty)
    }

    @Test func aLongStallRunsAtMostTheCappedNumberOfSteps() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        #expect(runtime.advance(by: 30) == CombatLoopRuntime.maximumStepsPerAdvance)
    }
}
