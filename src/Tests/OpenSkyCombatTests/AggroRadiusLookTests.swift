// A warning actor's head and aim, and a stranger NPC as its target
// (docs/skyrim/ai/aggro-radius.md).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct AggroRadiusLookTests {
    private typealias Fixture = CombatLoopFixture

    private let radius = AggroRadius(warn: 2048, warnOrAttack: 1024, attack: 256)

    @Test func theHeadStaysOnTheTargetForFiveSecondsAfterItLeaves() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)

        Fixture.run(runtime, seconds: 0.5)
        #expect(world.looks[Fixture.opponent] == AggroLook(target: .player, seconds: nil))
        #expect(world.turns[Fixture.opponent] == .zero)

        world.player = MeleeAttacker(key: .player, feet: SIMD3(-5000, 0, 0), facing: 0)
        Fixture.run(runtime, seconds: 0.5)
        #expect(world.looks[Fixture.opponent] == AggroLook(
            target: .player, seconds: CombatFightJoining.aggroLookSeconds
        ))
        #expect(world.packageResumes == [Fixture.opponent], "the warning stopped its walk")
    }

    /// The reaction test alone: a teammate counts as the player, and a guard that is a
    /// teammate itself takes only someone who fights the player or the guard.
    @Test func aGuardWouldAttackAStrangerButNoFriend() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        let guardKey = Fixture.opponent
        let other = Fixture.second
        let pair = CombatFoePair(observer: guardKey, target: other)
        world.pairReactions[pair] = .friend
        #expect(!runtime.wouldAttack(other, observer: guardKey))
        world.pairReactions[pair] = .neutral
        #expect(runtime.wouldAttack(other, observer: guardKey))
        world.reactions[guardKey] = .ally
        #expect(!runtime.wouldAttack(.player, observer: guardKey))
        runtime.command(other, by: .player)
        #expect(!runtime.wouldAttack(other, observer: guardKey))
        world.aggressions[guardKey] = AggroRadiusRule.frenzied
        #expect(runtime.wouldAttack(other, observer: guardKey))
        runtime.dismiss(other)
        runtime.command(guardKey, by: .player)
        #expect(!runtime.wouldAttack(other, observer: guardKey))
    }

    @Test func anArcherTurnsToWhereItsArrowWouldMeetTheTarget() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        world.weapons[Fixture.opponent] = MeleeWeaponProfile(damage: 6, reach: 1, handType: .bow)
        world.aimPoints[Fixture.opponent] = SIMD3(0, 40, 0)

        Fixture.run(runtime, seconds: 0.5)
        #expect(world.turns[Fixture.opponent] == SIMD3(0, 40, 0))
        #expect(Set(world.turnKinds[Fixture.opponent] ?? []) == [.aimedWeapon])

        world.weapons[Fixture.opponent] = MeleeWeaponProfile(damage: 6, reach: 1, handType: .staff)
        Fixture.run(runtime, seconds: 0.5)
        #expect(world.turns[Fixture.opponent] == .zero)
        #expect(Set(world.turnKinds[Fixture.opponent] ?? []) == [.aimedWeapon])
    }

    @Test func aSwordTurnsFirstAsAStartAndThenByTheRace() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        Fixture.run(runtime, seconds: 0.5)
        let kinds = world.turnKinds[Fixture.opponent] ?? []
        #expect(kinds.first == .warningStart)
        #expect(kinds.count > 1)
        #expect(kinds.dropFirst().allSatisfy { $0 == .warning })
    }

    /// A guard's package asks for the same turn, and hears whether the line may be said.
    @Test func aGuardTurnsToItsIntruder() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.turnsActors = false
        world.actors = [CombatActorObservation(
            key: Fixture.opponent, feet: SIMD3(500, 0, 0), heading: .pi / 2
        )]
        #expect(!runtime.turnToWarn(.player, by: Fixture.opponent, starts: true))
        world.turnsActors = true
        runtime.turnToWarn(.player, by: Fixture.opponent, starts: false)
        #expect(runtime.turnToWarn(.player, by: Fixture.opponent, starts: false))
        #expect(world.turnKinds[Fixture.opponent] == [.warningStart, .warning, .warning])
        #expect(world.turns[Fixture.opponent] == .zero)
        #expect(runtime.turnToWarn(Fixture.second, by: Fixture.opponent, starts: false))
        #expect(world.turnKinds[Fixture.opponent]?.count == 3, "nobody is there")
    }

    /// Two NPCs that are both strangers to the player: one warns the other, then fights it.
    @Test func aStrangerNPCIsWarnedThenFought() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        let stranger = Fixture.second
        world.player = MeleeAttacker(key: .player, feet: SIMD3(-9000, 0, 0), facing: 0)
        world.actors.append(CombatActorObservation(key: stranger, feet: SIMD3(1000, 0, 0)))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: SIMD3(1000, 0, 0))
        world.pairReactions[CombatFoePair(observer: Fixture.opponent, target: stranger)] = .neutral

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches[Fixture.opponent]?.target == stranger)
        #expect(world.looks[Fixture.opponent] == AggroLook(target: stranger, seconds: nil))

        Fixture.run(runtime, seconds: AggroRadiusRule.warnInterval * 4)
        #expect(runtime.combatTarget(of: Fixture.opponent) == stranger)
        #expect(runtime.hostility(of: Fixture.opponent) == .neutral)
        #expect(!world.raised.contains(AggroRadiusRule.sheatheEvent), "it fights on")
        #expect(world.looks[Fixture.opponent]?.seconds == CombatFightJoining.aggroLookSeconds)
    }

    @Test func aFriendlyNPCIsNotWarned() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        let friend = Fixture.second
        world.player = MeleeAttacker(key: .player, feet: SIMD3(-9000, 0, 0), facing: 0)
        world.actors.append(CombatActorObservation(key: friend, feet: SIMD3(1000, 0, 0)))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: SIMD3(1000, 0, 0))
        world.pairReactions[CombatFoePair(observer: Fixture.opponent, target: friend)] = .friend

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches[Fixture.opponent] == nil)

        world.aggressions[friend] = AggroRadiusRule.frenzied
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches[Fixture.opponent]?.target == friend)
    }
}
