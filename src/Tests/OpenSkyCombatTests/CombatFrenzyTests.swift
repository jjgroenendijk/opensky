// Frenzy ends the fight its actor is in as it starts, and once more as it ends
// (docs/skyrim/magic/archetypes.md#influence).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyMagicInterface
import simd
import Testing

@MainActor
struct CombatFrenzyTests {
    private typealias Fixture = CombatLoopFixture
    private static let citizen = Fixture.opponent
    private static let bandit = Fixture.second

    /// A citizen under Frenzy beside a bandit that fights back, far from the unseen player.
    private static func frenziedFight() -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.actors.append(CombatActorObservation(
            key: bandit, feet: SIMD3(560, 0, 0), name: "Bandit"
        ))
        world.weapons[bandit] = MeleeWeaponProfile(damage: 5, reach: 1)
        let sight = CombatFoePair(observer: citizen, target: bandit)
        world.pairAwareness[sight] = .detected(at: SIMD3(560, 0, 0))
        world.influences[citizen] = ActorMagicInfluence(isFrenzied: true)
        return (runtime, world)
    }

    @Test func frenzyEndsTheRunningFightAndTheActorFightsAnew() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 0.1)
        #expect(world.packageResumes.isEmpty)
        #expect(runtime.behaviors[Self.citizen]?.fightCount == 1)

        world.influences[Self.citizen] = ActorMagicInfluence(isFrenzied: true)
        Fixture.run(runtime, seconds: 0.1)
        #expect(world.packageResumes == [Self.citizen])
        #expect(runtime.behaviors[Self.citizen]?.fightCount == 2)
    }

    @Test func theEndOfFrenzyEndsTheFightOnBothSides() {
        let (runtime, world) = Self.frenziedFight()
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)
        #expect(runtime.combatTarget(of: Self.citizen) == Self.bandit)
        #expect(runtime.combatTarget(of: Self.bandit) == Self.citizen)

        world.influences[Self.citizen] = nil
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)
        #expect(runtime.combatTarget(of: Self.citizen) == nil)
        #expect(runtime.combatTarget(of: Self.bandit) == nil)
        #expect(runtime.frenzied.isEmpty)
    }

    @Test func anActorWithALeaderAttacksNoBystanderUnderFrenzy() {
        for isTeammate in [true, false] {
            let (runtime, world) = Self.frenziedFight()
            if isTeammate {
                world.teammates = [Self.citizen]
            } else {
                runtime.command(Self.citizen, by: .generated(7))
            }
            Fixture.run(runtime, seconds: Fixture.cycleSeconds)
            #expect(runtime.combatTarget(of: Self.citizen) == nil)
            #expect(runtime.combatTarget(of: Self.bandit) == nil)
        }
    }

    /// The bandit fights the player too, so it only drops the citizen.
    @Test func anAttackerWithAnotherFoeFightsOn() {
        let (runtime, world) = Self.frenziedFight()
        runtime.setHostility(.hostile, on: Self.bandit)
        world.awareness[Self.bandit] = .detected(at: world.player.feet)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds * 2)
        #expect(runtime.combatTarget(of: Self.bandit) == Self.citizen)

        world.influences[Self.citizen] = nil
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)
        #expect(runtime.combatTarget(of: Self.bandit) == .player)
    }

    /// The bandit still hates the player, but has not seen it, so its flight just ends.
    @Test func anActorThatFleesFromTheFrenziedOneForgetsIt() {
        let (runtime, world) = Self.frenziedFight()
        runtime.setHostility(.hostile, on: Self.bandit)
        world.influences[Self.bandit] = ActorMagicInfluence(isFrightened: true)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)
        #expect(runtime.phase(of: Self.bandit) == .fleeing)
        #expect(runtime.combatTarget(of: Self.bandit) == Self.citizen)

        world.influences[Self.citizen] = nil
        Fixture.run(runtime, seconds: 0.5)
        #expect(runtime.phase(of: Self.bandit) == .idle)
    }

    /// The bandit sees the player as well, so its flight goes on without a break.
    @Test func anActorThatFleesFromAnotherFoeTooFleesOn() {
        let (runtime, world) = Self.frenziedFight()
        runtime.setHostility(.hostile, on: Self.bandit)
        world.awareness[Self.bandit] = .detected(at: world.player.feet)
        world.influences[Self.bandit] = ActorMagicInfluence(isFrightened: true)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds * 2)
        #expect(runtime.phase(of: Self.bandit) == .fleeing)
        #expect(runtime.combatTarget(of: Self.bandit) == Self.citizen)
        let fights = runtime.behaviors[Self.bandit]?.fightCount

        world.influences[Self.citizen] = nil
        Fixture.run(runtime, seconds: 0.5)
        #expect(runtime.phase(of: Self.bandit) == .fleeing)
        #expect(runtime.behaviors[Self.bandit]?.fightCount == fights)
        #expect(!world.packageResumes.contains(Self.bandit))
    }
}
