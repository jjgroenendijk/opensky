// The magic of an NPC fighter in a running fight: what it readies, when it casts, and what
// breaks a cast off (docs/skyrim/combat/npc-casting.md).

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct CombatLoopMagicTests {
    private typealias Fixture = CombatLoopFixture
    private typealias Magic = CombatMagicFixture
    private static let mage = CombatLoopFixture.opponent

    /// A bold mage 600 units from the player with these items.
    private static func fight(
        _ items: [CombatMagicItem], magicka: Float = 100
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: SIMD3(600, 0, 0))
        var style = CombatStyleTuning.neutral
        style.offensiveMultiplier = 1
        style.defensiveMultiplier = 1
        world.styles[mage] = style
        world.weapons[mage] = .unarmed
        world.shieldless = [mage]
        world.magic.give(items, magicka: magicka, to: mage)
        Fixture.engage(runtime, world)
        return (runtime, world)
    }

    /// Runs steps until `condition` holds. False when ten seconds pass first.
    private static func run(_ runtime: CombatLoopRuntime, until condition: () -> Bool) -> Bool {
        for _ in 0 ..< 600 where !condition() {
            Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        }
        return condition()
    }

    @Test func aMageReadiesItsSpellInBothHandsAndCasts() {
        let bolt = Magic.bolt()
        let (runtime, world) = Self.fight([bolt])
        #expect(Self.run(runtime) { !world.magic.releases.isEmpty })
        #expect(world.heldSets.first?.spells == [.right: bolt.spell, .left: bolt.spell])
        #expect(runtime.magics[Self.mage]?.castingHands == [.left, .right])
        #expect(world.fireLines.first?.weapon == .spell(bolt.spell))
        #expect(world.turns[Self.mage] == world.player.feet)
        #expect(runtime.behaviors[Self.mage]?.attackCount == 0, "a hand with magic never swings")
    }

    @Test func aSpellNobodyCanPayForIsNeverCast() {
        let (runtime, world) = Self.fight([Magic.bolt()], magicka: 19)
        Fixture.run(runtime, seconds: 4)
        #expect(world.magic.begins.isEmpty)
        #expect(world.heldSets.allSatisfy { $0.spells.isEmpty })
    }

    /// The feet are in range, and the hand the spell leaves from is not.
    @Test func theRangeCountsFromTheLaunchPoint() {
        let (runtime, world) = Self.fight([Magic.bolt()])
        world.magic.launchPoints[Self.mage] = SIMD3(600, 0, 4000)
        Fixture.run(runtime, seconds: 4)
        #expect(world.magic.begins.isEmpty)
    }

    @Test func aRefusedCastIsTriedAgain() {
        let (runtime, world) = Self.fight([Magic.bolt()])
        world.magic.beginsCasts = false
        #expect(Self.run(runtime) { world.magic.begins.count > 3 })
        #expect(world.magic.releases.isEmpty)
        #expect(runtime.magics[Self.mage]?.isHandCasting == false)
    }

    /// A mage whose cast is held ready, because its line is blocked.
    private static func charged() -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = fight([Magic.bolt()])
        world.linesAreBlocked = true
        #expect(run(runtime) { runtime.magics[mage]?.isHandCasting == true })
        return (runtime, world)
    }

    @Test func aStaggerBreaksTheCastOff() {
        let (runtime, world) = Self.charged()
        runtime.noteStagger(of: Self.mage)
        #expect(!world.magic.stops.isEmpty)
        #expect(world.magic.lostPayments == world.magic.stops.count)
        #expect(runtime.magics[Self.mage]?.isHandCasting == false)
    }

    @Test func theEndOfTheFightBreaksTheCastOff() {
        let (runtime, world) = Self.charged()
        runtime.stopCombat(Self.mage)
        #expect(!world.magic.stops.isEmpty)
        #expect(world.magic.lostPayments == 0)
        #expect(world.magic.casters[Self.mage]?.phases.values.allSatisfy { $0 == .idle } == true)
    }

    @Test func aHeldSpellStopsAfterItsTime() {
        let (runtime, world) = Self.fight([Magic.bolt(isHeld: true)])
        #expect(Self.run(runtime) { !world.magic.begins.isEmpty })
        #expect(world.magic.stops.isEmpty)
        for _ in 0 ..< 2 where world.magic.stops.isEmpty {
            _ = Self.run(runtime) { !world.magic.stops.isEmpty }
        }
        #expect(!world.magic.stops.isEmpty)
        #expect(world.magic.releases.isEmpty)
    }

    @Test func aHurtFighterDrinksItsPotionOnceAndThenWaits() {
        let (runtime, world) = Self.fight([Magic.potion()])
        Fixture.run(runtime, seconds: 2)
        #expect(world.magic.drinks.isEmpty)
        world.healthFractions[Self.mage] = 0.4
        Fixture.run(runtime, seconds: 2)
        #expect(world.magic.drinks == [FormID(0x71)])
        #expect(runtime.magics[Self.mage]?.potionLoop.wait ?? 0 > 0)
    }

    @Test func aFighterShoutsOnlyWithAReadyVoice() {
        let shout = Magic.shout()
        let (runtime, world) = Self.fight([shout])
        world.magic.casters[Self.mage]?.voice.recovery = 3
        Fixture.run(runtime, seconds: 3)
        #expect(world.magic.shouts.isEmpty)
        world.magic.casters[Self.mage]?.voice.recovery = 0
        #expect(Self.run(runtime) { !world.magic.shouts.isEmpty })
        #expect(world.magic.shouts.first == shout.spell)
    }

    /// A ward starts when the player swings at its caster.
    @Test func aWardWaitsForAThreat() {
        var ward = Magic.spell(.ward)
        ward.isConcentration = true
        ward.targetsSelf = true
        let (runtime, world) = Self.fight([ward])
        world.player = MeleeAttacker(key: .player, feet: SIMD3(480, 0, 0), facing: 0)
        Fixture.run(runtime, seconds: 3)
        #expect(world.magic.begins.isEmpty)
        world.magic.shotsOnTheirWay = [Self.mage]
        #expect(Self.run(runtime) { !world.magic.begins.isEmpty })
        world.magic.shotsOnTheirWay = []
        #expect(Self.run(runtime) { !world.magic.stops.isEmpty })
    }

    @Test func aRaisedCorpseIsKnownWhileTheCastRuns() {
        var raise = Magic.spell(.reanimate, duration: 60)
        raise.corpse = .generated(99)
        let (runtime, world) = Self.fight([raise])
        #expect(runtime.corpseToRaise(by: Self.mage) == nil)
        world.linesAreBlocked = true
        #expect(Self.run(runtime) { runtime.corpseToRaise(by: Self.mage) != nil })
        #expect(runtime.corpseToRaise(by: Self.mage) == .generated(99))
    }

    /// The aim of a shout is asked only when its spell needs one.
    @Test func aShoutWithAnAimWaitsForAFreeLine() {
        var shout = Magic.shout()
        shout.needsAim = true
        let (runtime, world) = Self.fight([shout])
        world.linesAreBlocked = true
        Fixture.run(runtime, seconds: 3)
        #expect(world.magic.shouts.isEmpty)
        world.linesAreBlocked = false
        #expect(Self.run(runtime) { !world.magic.shouts.isEmpty })
    }

    // MARK: - The aim of a spell that leaves

    /// The live aim gives the release delay back as its x.
    private static func aimPoint(
        _ runtime: CombatLoopRuntime, by caster: ReferenceKey = mage, isHeld: Bool = false
    ) -> SIMD3<Float>? {
        runtime.castAimPoint(
            of: NPCSpellAim(
                origin: .zero, point: .one, velocity: .zero,
                profile: ProjectileProfile(speed: 1000, gravityFactor: 0), isNoisy: !isHeld
            ), at: .player, by: caster
        )
    }

    @Test func aShoutAimsUntilItLeavesAndASpellKeepsItsTestedAim() {
        let (runtime, world) = Self.fight([Magic.bolt(), Magic.shout()])
        world.liveAim = { SIMD3($0.releaseSeconds, 0, 0) }
        world.graphSeconds = 0.25
        world.magic.shoutAim.releaseSeconds = 1.4
        world.magic.casters[Self.mage]?.voice.isReady = false
        #expect(Self.run(runtime) {
            runtime.magics[Self.mage]?.hands.values.contains { $0.releaseSeconds != nil } == true
        })
        runtime.magics[Self.mage]?.update(.right) { $0.aim = SIMD3(5, 5, 5) }
        runtime.magics[Self.mage]?.update(.left) { $0.aim = SIMD3(5, 5, 5) }
        #expect(Self.aimPoint(runtime) == SIMD3(5, 5, 5))
        runtime.magics[Self.mage]?.shoutLoop.began()
        runtime.magics[Self.mage]?.shoutReleaseSeconds = 1.4
        #expect(Self.aimPoint(runtime) == SIMD3(1.4, 0, 0))
        #expect(Self.aimPoint(runtime, by: .generated(50)) == nil, "not in a fight")
    }

    @Test func aStartedShoutNotesItsDelay() {
        let (runtime, world) = Self.fight([Magic.shout()])
        world.magic.shoutAim.releaseSeconds = 0.7
        #expect(Self.run(runtime) { !world.magic.shouts.isEmpty })
        #expect(runtime.magics[Self.mage]?.shoutReleaseSeconds == 0.7)
    }

    /// The delay is found while the spell charges, and it is gone after the cast.
    @Test func aRunningSpellAimsLiveWithItsDelay() {
        let (runtime, world) = Self.fight([Magic.bolt(isHeld: true)])
        world.liveAim = { SIMD3($0.releaseSeconds, 0, 0) }
        world.graphSeconds = 0.3
        #expect(Self.run(runtime) {
            runtime.magics[Self.mage]?.hands.values
                .contains { $0.cast.runningSeconds > 0 } == true
        })
        #expect(Self.aimPoint(runtime, isHeld: true) == SIMD3(0.3, 0, 0))
        runtime.stopCasts(of: Self.mage)
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        #expect(runtime.magics[Self.mage]?.hands.values
            .allSatisfy { $0.cast.isCasting || $0.releaseSeconds == nil } == true)
    }

    /// A target the group lost keeps a charged spell in the hand.
    @Test func aChargedSpellWaitsForATargetTheGroupNotices() {
        let (runtime, world) = Self.charged()
        var lost = CombatTargetRecord()
        lost.phase = .lost
        lost.lastKnown = world.player.feet
        world.groups.records[.player] = lost
        world.linesAreBlocked = false
        Fixture.run(runtime, seconds: 1)
        #expect(world.magic.releases.isEmpty)
        world.groups.records[.player] = nil
        #expect(Self.run(runtime) { !world.magic.releases.isEmpty })
    }
}

extension CombatLoopMagicTests {
    /// A shot leads its target by the speed the world gives.
    @Test func theWorldGivesTheSpeedOfATarget() {
        let (runtime, world) = Self.fight([Magic.bolt()])
        world.targetVelocities[.player] = SIMD3(0, 100, 0)
        #expect(runtime.targetVelocity(of: .player) == SIMD3(0, 100, 0))
        #expect(runtime.targetVelocity(of: .generated(99)) == .zero)
    }
}
