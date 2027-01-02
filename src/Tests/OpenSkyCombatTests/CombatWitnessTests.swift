// Who turns on an attacker or a killer it saw
// (docs/skyrim/crime/violent-crimes.md#a-witness-to-an-attack).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

@MainActor
struct CombatWitnessTests {
    private typealias Fixture = CombatLoopFixture
    private static let victim = Fixture.opponent
    private static let friend = Fixture.second

    nonisolated private static func facts(_ change: (inout CombatWitnessFacts) -> Void)
        -> CombatWitnessFacts
    {
        var facts = CombatWitnessFacts()
        facts.detectsVictim = true
        facts.detectsAttacker = true
        change(&facts)
        return facts
    }

    @Test(arguments: [CombatWitnessEvent.Kind.attack, .killing])
    nonisolated func aFriendMustDetectTheVictim(kind: CombatWitnessEvent.Kind) {
        var facts = Self.facts { $0.isFriendOfVictim = true }
        #expect(facts.turnsOnAttacker(after: kind))
        facts.detectsAttacker = false
        #expect(facts.turnsOnAttacker(after: kind))
        facts.detectsVictim = false
        #expect(!facts.turnsOnAttacker(after: kind))
    }

    /// One that detects the attacker and cares about the crime raises the alarm.
    @Test func onlyAnEnemyThatCaresFightsAtOnce() {
        var facts = Self.facts {
            $0.isFriendOfVictim = true
            $0.caresAboutCrime = true
        }
        #expect(!facts.turnsOnAttacker(after: .attack))
        facts.isHostileToAttacker = true
        #expect(facts.turnsOnAttacker(after: .attack))
        #expect(!facts.turnsOnAttacker(after: .killing))
        facts.isInCombat = true
        #expect(!facts.turnsOnAttacker(after: .attack))
        facts.isInCombat = false
        facts.isGuard = true
        #expect(!facts.turnsOnAttacker(after: .attack), "a guard pursues")
    }

    @Test func aFriendOfBothTurnsOnlyOnAKillerOfItsOwnFaction() {
        var facts = Self.facts {
            $0.isFriendOfVictim = true
            $0.isFriendOfAttacker = true
            $0.detectsAttacker = false
        }
        #expect(!facts.turnsOnAttacker(after: .killing))
        facts.caresAboutCrime = true
        #expect(facts.turnsOnAttacker(after: .killing))
        #expect(facts.turnsOnAttacker(after: .attack))
        facts.detectsAttacker = true
        #expect(!facts.turnsOnAttacker(after: .killing), "it reports the crime instead")
    }

    @Test func aGuardActsForItsOwnFactionOnly() {
        var facts = Self.facts { $0.isGuard = true }
        #expect(!facts.turnsOnAttacker(after: .attack))
        facts.caresAboutCrime = true
        #expect(!facts.turnsOnAttacker(after: .attack), "it pursues the attacker")
        facts.detectsAttacker = false
        #expect(facts.turnsOnAttacker(after: .attack))
        #expect(Self.facts { $0.isHostileToAttacker = true }.turnsOnAttacker(after: .killing))
    }

    /// Two actors that stand calm beside the player.
    private static func session() -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: SIMD3(300, 0, 0))
        world.actors.append(CombatActorObservation(key: friend, feet: SIMD3(500, 0, 0)))
        world.hostility = [:]
        world.witnesses.crowd = [victim, friend]
        return (runtime, world)
    }

    @Test func aFriendWaitsForItsChecksAndThenFightsTheKiller() {
        let (runtime, world) = Self.session()
        world.kill(Self.victim)
        world.player = MeleeAttacker(key: .player, feet: SIMD3(10, 20, 0), facing: 0)
        runtime.noteKillingSeen(of: Self.victim)
        Fixture.run(runtime, seconds: 0.5)
        #expect(!runtime.isFighting(Self.friend))

        world.witnesses.facts[Self.friend] = Self.facts { $0.isFriendOfVictim = true }
        // An angry actor accepts the player as a target.
        world.hostility[Self.friend] = .hostile
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.combatTargets(of: Self.friend) == [.player])
        #expect(world.witnesses.angry == [Self.friend])
        #expect(world.witnesses.speakers == [Self.friend])
        let points = runtime.groups.group(of: Self.friend)?.searchPoints.points
        #expect(points?.map(\.place) == [SIMD3(10, 20, 0)])
        #expect(runtime.pendingWitnesses.isEmpty)
    }

    /// The state of the group counts at the moment the witness turns on the player.
    @Test(arguments: [true, false])
    func onlyAWitnessWhoseGroupSearchesChargesLater(isSearching: Bool) throws {
        let (runtime, world) = Self.session()
        let loopWorld = try #require(runtime.world)
        runtime.noteAttackSeen(by: .player, on: Self.victim)
        #expect(runtime.startCombat(Self.friend, with: Self.victim))
        if let group = runtime.groups.id(of: Self.friend) {
            runtime.groups[group]?.isSearching = isSearching
        }
        world.witnesses.facts[Self.friend] = Self.facts { $0.isFriendOfVictim = true }
        world.hostility[Self.friend] = .hostile
        runtime.judgeWitnesses(world: loopWorld)
        #expect(world.witnesses.laterCharges.isEmpty, "the test comes one update later")
        runtime.judgeWitnesses(world: loopWorld)
        runtime.judgeWitnesses(world: loopWorld)
        #expect(world.witnesses.laterCharges == (isSearching ? [Self.friend] : []))
        #expect(runtime.pendingWitnesses.isEmpty)
    }

    @Test func theFirstBlowIsSeenAndAFightUnderWayIsNot() {
        let (runtime, world) = Self.session()
        runtime.noteAttackSeen(by: .player, on: Self.victim)
        #expect(runtime.pendingWitnesses.map(\.waiting) == [[Self.friend]])
        runtime.noteAttackSeen(by: .player, on: Self.victim)
        #expect(runtime.pendingWitnesses.count == 1)

        world.guards = [Self.friend]
        runtime.pendingWitnesses = []
        runtime.noteAttackSeen(by: Self.friend, on: Self.victim)
        #expect(runtime.pendingWitnesses.isEmpty, "a guard may strike")
        world.guards = []
        world.hostility[Self.victim] = .hostile
        runtime.noteAttackSeen(by: .player, on: Self.victim)
        #expect(runtime.pendingWitnesses.isEmpty, "the victim was hostile already")
        world.hostility = [:]
        world.witnesses.reports = false
        runtime.noteAttackSeen(by: .player, on: Self.victim)
        #expect(runtime.pendingWitnesses.isEmpty)
    }
}
