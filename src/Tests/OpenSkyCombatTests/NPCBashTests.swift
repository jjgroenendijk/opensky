// An NPC's bash: the bash pool pick, the Bash line, the bash reach, and the bash damage.
// Rules: docs/skyrim/combat/blocking.md ("Bash").

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import Testing

@MainActor
struct NPCBashTests {
    private static let opponent = CombatLoopFixture.opponent

    private static func attack(_ flags: RaceAttack.Flags) -> NPCAttack {
        var data = RaceAttack.Properties()
        data.flags = flags
        data.attackChance = 1
        return NPCAttack(event: "bashStart", data: data)
    }

    @Test func aBashAttackMakesABashBlowThatDealsTheBashDamage() {
        let bash = CombatNPCBlowLanding.blow(
            by: Self.opponent, weapon: .unarmed, attack: Self.attack(.bash)
        )
        #expect(bash.kind == .bash)
        let power = CombatNPCBlowLanding.blow(
            by: Self.opponent, weapon: .unarmed, attack: Self.attack([.bash, .powerAttack])
        )
        #expect(power.kind == .powerBash)
        let world = FakeCombatWorld()
        let landing = CombatNPCBlowLanding(
            world: world, settings: .synthetic, skillUses: .vanilla, staggers: .vanilla
        )
        let sword = MeleeWeaponProfile(damage: 10, reach: 1, handType: .sword)
        let plain = landing.appliedDamage(by: Self.opponent, weapon: sword, on: .player)
        let bashed = landing.appliedDamage(
            by: Self.opponent, weapon: sword, on: .player, attack: Self.attack(.bash)
        )
        let source = BashSource(
            weaponDamage: 10, shieldRating: nil,
            blockSkill: world.combatBlockSkill(of: Self.opponent)
        )
        let expected = MeleeBash.damage(source, isPlayer: false, isPower: false, settings: .vanilla)
        #expect(abs(bashed / plain - expected / 10) < 0.001)
        world.shieldRatings[Self.opponent] = 30
        let shielded = landing.appliedDamage(
            by: Self.opponent, weapon: sword, on: .player, attack: Self.attack(.bash)
        )
        #expect(shielded > bashed)
    }

    @Test func theBashPoolTakesOnlyRightHandBashes() {
        let entries = [
            RaceAttack(properties: Self.attack(.bash).data, event: "bashStart"),
            RaceAttack(properties: Self.attack([.bash, .leftHand]).data, event: "bashLeft"),
            RaceAttack(properties: Self.attack([]).data, event: "attackStart")
        ]
        var situation = NPCAttackSituation()
        situation.pool = .bash
        let events = NPCAttackPick.candidates(entries, situation: situation).map(\.attack.event)
        #expect(events == ["bashStart"])
    }

    /// A styled opponent with a sword, whose bash value makes its offensive bash certain.
    @Test func aStyledOpponentBashesThePlayerAndSaysTheBashLine() {
        let (runtime, world) = CombatLoopFixture.session()
        world.weapons[Self.opponent] = MeleeWeaponProfile(
            damage: 12, reach: 1, handType: .sword
        )
        var style = CombatStyleTuning.neutral
        style.offensiveMultiplier = 0
        style.bash.bash = 1000
        world.styles[Self.opponent] = style
        var data = Self.attack(.bash).data
        data.strikeAngle = 180
        world.raceAttacks[Self.opponent] = [RaceAttack(properties: data, event: "bashStart")]
        CombatLoopFixture.engage(runtime, world)
        var elapsed: Float = 0
        while world.damage[.player] == nil, elapsed < 5 {
            CombatLoopFixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
            elapsed += CombatLoopRuntime.fixedStepSeconds
        }
        #expect(world.bashLines.first == [Self.opponent, .player])
        #expect(world.clips.contains { $0.clip == .bash && $0.key == Self.opponent })
        #expect(runtime.swings.pickedAttacks[Self.opponent]?.event == "bashStart")
        #expect((runtime.behaviors[Self.opponent]?.bashCount ?? 0) >= 1)
        #expect(world.damage[.player] != nil)
    }

    private func land(
        _ attack: NPCAttack?, on target: ReferenceKey, in world: FakeCombatWorld,
        stagger: Float = 1
    ) -> CombatNPCBlowLanding.BlowReaction {
        var staggers = StaggerSettings.vanilla
        staggers.attackChance = 100
        let landing = CombatNPCBlowLanding(
            world: world, settings: .synthetic, skillUses: .vanilla, staggers: staggers
        )
        var random = ConditionRandom(seed: 3)
        let sword = MeleeWeaponProfile(damage: 10, reach: 1, stagger: stagger, handType: .sword)
        return landing.land(
            from: (Self.opponent, .zero), weapon: (sword, attack), to: target, random: &random
        )
    }

    /// A bash on the player that swings gives the large recoil; any other one staggers by
    /// the bash formula: (0.5 + 0.01 x Block) x the sword's 0.2.
    @Test func anNPCsBashStaggersThePlayerOrBreaksItsSwing() {
        let world = FakeCombatWorld()
        let open = land(Self.attack(.bash), on: .player, in: world)
        #expect(open.staggers && !open.recoils)
        #expect(world.raised.contains(CombatGraphNames.staggerStart))
        world.hitFacts.targetAttacks = true
        let swinging = land(Self.attack(.bash), on: .player, in: world)
        #expect(swinging.staggers && swinging.hit?.playedReaction == true)
        #expect(world.raised.last == CombatGraphNames.recoilLargeStart)
    }

    /// A blocked bash gives Block Hit alone, and the basher does not recoil.
    @Test func aBlockedBashDoesNotStagger() {
        let world = FakeCombatWorld()
        world.blocks[.player] = .weapon
        world.hitFacts.targetBlocks = true
        let reaction = land(Self.attack(.bash), on: .player, in: world)
        #expect(!reaction.staggers && !reaction.recoils)
        #expect(world.raised == [CombatGraphNames.blockHitStart])
    }

    /// A blocked blow staggers first and plays Block Hit after it, and its attacker recoils.
    @Test func aBlowOnAnNPCReachesItsOwnGraph() {
        let world = FakeCombatWorld()
        let ally = CombatLoopFixture.second
        world.graphActors = [ally]
        world.blocks[ally] = .weapon
        world.hitFacts.targetBlocks = true
        let reaction = land(nil, on: ally, in: world)
        #expect(reaction.staggers && reaction.recoils && reaction.hit == nil)
        #expect(world.actorEvents.map(\.name) == [
            CombatGraphNames.staggerStart, CombatGraphNames.blockHitStart
        ])
        #expect(world.actorEvents.allSatisfy { $0.key == ally })
        #expect(world.actorVariables[ally]?[CombatGraphNames.staggerMagnitude] != nil)
    }

    /// The graph's own end stops the recoil, and a stagger replaces it. A graph that does not
    /// take the event recoils for the stagger phase.
    @Test func aBouncedAttackerRecoilsUntilItsGraphEndsIt() {
        for end in [CombatGraphNames.recoilStop, CombatGraphNames.staggerStart] {
            let (runtime, world) = CombatLoopFixture.session()
            CombatLoopFixture.engage(runtime, world)
            CombatLoopFixture.run(runtime, seconds: 0.5)
            world.graphActors = [Self.opponent]
            runtime.startRecoil(of: Self.opponent, world: world)
            #expect(world.actorEvents.last?.name == CombatGraphNames.recoilStart)
            #expect(runtime.actionFacts(of: Self.opponent)?.isRecoiling == true)
            #expect(runtime.actionFacts(of: Self.opponent)?.isStaggered == false)
            runtime.hearGraphEvent("SoundPlay", from: Self.opponent)
            #expect(runtime.isRecoiling(Self.opponent))
            runtime.hearGraphEvent(end, from: Self.opponent)
            #expect(!runtime.isRecoiling(Self.opponent))
        }
        let (runtime, world) = CombatLoopFixture.session()
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 0.5)
        world.graphless = [Self.opponent]
        runtime.startRecoil(of: Self.opponent, world: world)
        #expect(runtime.isRecoiling(Self.opponent))
        CombatLoopFixture.run(runtime, seconds: 5)
        #expect(!runtime.isRecoiling(Self.opponent))
    }

    @Test func aRecoilTheGraphRefusesEnds() {
        let (runtime, world) = CombatLoopFixture.session()
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 0.5)
        world.graphActors = [Self.opponent]
        runtime.startRecoil(of: Self.opponent, world: world)
        CombatLoopFixture.run(runtime, seconds: 0.1)
        #expect(runtime.isRecoiling(Self.opponent), "the graph has not answered yet")
        world.tookEvents[CombatGraphNames.recoilStart] = false
        CombatLoopFixture.run(runtime, seconds: 0.1)
        #expect(!runtime.isRecoiling(Self.opponent))
    }

    @Test func aBashWithNoPickGoesBackToTheLoop() {
        let (runtime, world) = CombatLoopFixture.session()
        world.weapons[Self.opponent] = MeleeWeaponProfile(
            damage: 12, reach: 1, handType: .sword
        )
        var style = CombatStyleTuning.neutral
        style.offensiveMultiplier = 0
        style.bash.bash = 1000
        world.styles[Self.opponent] = style
        var data = Self.attack(.bash).data
        data.recoveryTime = 1000
        world.raceAttacks[Self.opponent] = [RaceAttack(properties: data, event: "bashStart")]
        runtime.attackUses[Self.opponent] = ["bashstart": 0]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 1)
        #expect(world.bashLines.isEmpty)
        #expect(runtime.behaviors[Self.opponent]?.bashCount == 0)
        #expect(runtime.behaviors[Self.opponent]?.isBashing == false)
    }
}
