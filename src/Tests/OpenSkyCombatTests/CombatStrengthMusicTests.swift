// Combat strength and battle music by the threat of the fight
// (docs/skyrim/combat/strength.md).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

@Suite("Combat strength and music")
struct CombatStrengthMusicTests {
    private typealias Fixture = CombatLoopFixture

    @Test func strengthFollowsTheDocumentedExample() {
        // Offense 20, DamageResist 100, 5 pieces: 20 / 0.73 x 200.
        let facts = CombatStrengthFacts(
            attackFigures: [20], armourRating: 100, armourPieces: 5, health: 200
        )
        let strength = CombatStrength.strength(facts, armourScaling: 0.12, armourBase: 0.03)
        #expect(abs(strength - 20 / 0.73 * 200) < 0.1)
    }

    @Test func theResistedShareStopsAt99Percent() {
        let facts = CombatStrengthFacts(attackFigures: [1], armourRating: 5000, health: 1)
        let strength = CombatStrength.strength(facts, armourScaling: 0.12, armourBase: 0.03)
        #expect(abs(strength - 100) < 0.01)
    }

    @Test func offenseFallsBackToUnarmedAndTakesTheInventoryBest() {
        #expect(CombatStrength.offense(CombatStrengthFacts(unarmedDamage: 4)) == 4)
        #expect(CombatStrength
            .offense(CombatStrengthFacts(attackFigures: [3], unarmedDamage: 4)) == 3)
        #expect(CombatStrength
            .offense(CombatStrengthFacts(attackFigures: [3], inventoryBest: 7)) == 7)
        #expect(CombatStrength.weaponFigure(damage: 10, speed: 1, ranged: true) == 2)
        #expect(CombatStrength.spellFigure(magnitudeSum: 30, castSeconds: 0.5, divides: true) == 20)
        #expect(CombatStrength
            .spellFigure(magnitudeSum: 30, castSeconds: 0.5, divides: false) == 30)
    }

    @Test func aFairFightIsDecidedOnceAfterOneSecond() {
        var state = CombatFairFight.undecided
        state = state.advanced(seconds: 0.5, searching: true) { (1, 1) }
        #expect(state == .undecided)
        state = state.advanced(seconds: 0.5, searching: false) { (1, 1) }
        state = state.advanced(seconds: 0.5, searching: false) { (1, 1) }
        #expect(state == .waiting(seconds: 0.5))
        let verdict = { (members: Float, targets: Float) in
            state.advanced(seconds: 0.5, searching: false) { (members, targets) }
        }
        #expect(verdict(1, 1) == .yes)
        #expect(verdict(2, 1) == .no)
        #expect(verdict(1, 0) == .no)
        let decided = CombatFairFight.yes.advanced(seconds: 1, searching: false) { (9, 1) }
        #expect(decided == .yes)
    }

    @Test func playerTargetedMusicNeedsStrongerSeenEnemies() {
        var settings = CombatMusicSettings.vanilla
        settings.playerTargetedRatio = 1
        var group = CombatMusicGroup(targetsPlayer: true)
        group.detectedStrengths = [40, 50]
        let wanted = { (player: Float, on: Bool) in
            CombatMusicRule.wanted(
                playerStrength: player, groups: [group], musicOn: on, settings: settings
            )
        }
        #expect(wanted(80, false))
        #expect(!wanted(90, false))
        #expect(wanted(900, true))
        group.lostPlayer = true
        #expect(!wanted(1, true))
    }

    @Test func nearCombatNeedsAFairFightInRangeThatThePlayerSees() {
        var group = CombatMusicGroup(targetsPlayer: false)
        group.fairFight = .yes
        group.memberDistances = [2000]
        group.playerDetectsMember = true
        group.memberStrength = 50
        let wanted = { (groups: [CombatMusicGroup], on: Bool) in
            CombatMusicRule.wanted(
                playerStrength: 40, groups: groups, musicOn: on, settings: .vanilla
            )
        }
        #expect(wanted([group], false))
        var far = group
        far.memberDistances = [3000]
        #expect(!wanted([far], false))
        #expect(wanted([far], true))
        var weak = group
        weak.memberStrength = 30
        #expect(!wanted([weak], false))
        // The first group in range fixes whether the player sees a member.
        var unseen = weak
        unseen.playerDetectsMember = false
        #expect(!wanted([unseen, group], false))
    }

    @Test func theStopTimerStartsAtTheFirstLossAndClearsOnlyOnAStart() {
        let settings = CombatMusicSettings.vanilla
        var music = CombatMusicSwitch()
        // Each decision is one second after the last; true when the music changed.
        func changes(_ wanted: [Bool]) -> [Bool] {
            wanted.map { music.decide(wanted: $0, seconds: 1, settings: settings) }
        }
        #expect(changes([true, false, false, false, false, false])
            == [true, false, false, false, false, false])
        #expect(changes([false]) == [true])
        #expect(!music.isOn)

        // The old timer kept running while the music was wanted again.
        #expect(changes([true, false, true, true, true, true, false])
            == [true, false, false, false, false, false, true])
    }

    @Test @MainActor func aFightAgainstWeakEnemiesStartsNoMusic() {
        let (runtime, world) = Fixture.session()
        world.strengthFacts[.player] = CombatStrengthFacts(unarmedDamage: 50, health: 100)
        world.strengthFacts[Fixture.opponent] = CombatStrengthFacts(unarmedDamage: 1, health: 10)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 3)
        #expect(runtime.state.isPlayerInCombat)
        #expect(world.musicChanges.isEmpty)
        #expect(runtime.musicThreat.playerStrength == 5000)
        #expect(runtime.musicThreat.enemyStrength == 10)
        #expect(!runtime.musicThreat.wanted)
    }

    @Test @MainActor func aFightersStrengthIsMeasuredAgain() {
        let (runtime, world) = Fixture.session()
        world.strengthFacts[Fixture.opponent] = CombatStrengthFacts(unarmedDamage: 1, health: 10)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 2)
        #expect(runtime.musicThreat.enemyStrength == 10)
        world.strengthFacts[Fixture.opponent] = CombatStrengthFacts(unarmedDamage: 1, health: 4)
        Fixture.run(runtime, seconds: 3)
        #expect(runtime.musicThreat.enemyStrength == 4)
    }

    @Test @MainActor func aFightAgainstStrongEnemiesStartsMusic() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 2)
        #expect(world.musicChanges == [true])
        #expect(runtime.musicThreat.enemyStrength == 1000)
        #expect(runtime.musicThreat.playerStrength == 100)
    }
}
