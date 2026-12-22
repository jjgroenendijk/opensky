// An NPC's picked attack reaches its blow: the power kind, the attack event, and the
// knockdown. Rules: docs/skyrim/combat/attack-data.md.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyMagicInterface
import Testing

@MainActor
struct NPCAttackLandingTests {
    private static func attack(_ event: String, knockdown: Float) -> NPCAttack {
        var data = RaceAttack.Properties()
        data.flags = .powerAttack
        data.knockdown = knockdown
        data.attackChance = 1
        return NPCAttack(event: event, data: data)
    }

    @Test func aPickedPowerAttackSetsTheBlowKindAndEvent() {
        let blow = CombatNPCBlowLanding.blow(
            by: CombatLoopFixture.opponent, weapon: .unarmed,
            attack: Self.attack("attackPowerStartForward", knockdown: 0)
        )
        #expect(blow.kind == .power)
        #expect(blow.attackEvent == "attackPowerStartForward")
        let plain = CombatNPCBlowLanding.blow(by: CombatLoopFixture.opponent, weapon: .unarmed)
        #expect(plain.kind == .normal)
        #expect(plain.attackEvent == nil)
    }

    @Test func aLandedAttackWithKnockdownPushesTheTargetDown() {
        let world = FakeCombatWorld()
        let landing = CombatNPCBlowLanding(
            world: world, settings: .synthetic, skillUses: .vanilla, staggers: .vanilla
        )
        var random = ConditionRandom(seed: 3)
        _ = landing.land(
            from: (CombatLoopFixture.opponent, .zero),
            weapon: (.unarmed, Self.attack("attackPowerStart", knockdown: 40)),
            to: .player, random: &random
        )
        #expect(world.knockdowns.map(\.magnitude) == [40])
        #expect(world.knockdownStaggerMults == [1])
        _ = landing.land(
            from: (CombatLoopFixture.opponent, .zero),
            weapon: (.unarmed, Self.attack("attackPowerStart", knockdown: 0)),
            to: .player, random: &random
        )
        #expect(world.knockdowns.count == 1)
    }

    /// The sweep hurts an enemy beside the player, but no ally, dead, or ethereal actor.
    @Test(arguments: [false, true])
    func aSweepAttackAlsoHitsTheOthersInItsArc(sweeps: Bool) {
        let (runtime, world) = CombatLoopFixture.session()
        let enemy = ReferenceKey.generated(501)
        let dead = ReferenceKey.generated(502)
        let ghost = ReferenceKey.generated(503)
        let ally = ReferenceKey.generated(504)
        for key in [enemy, dead, ghost, ally] {
            world.actors.append(CombatActorObservation(
                key: key, feet: world.player.feet, isDead: key == dead
            ))
        }
        var ethereal = ActorMagicInfluence()
        ethereal.isEthereal = true
        world.influences[ghost] = ethereal
        for key in [enemy, dead, ghost] {
            world.hostilePairs.insert(
                CombatFoePair(observer: CombatLoopFixture.opponent, target: key)
            )
        }
        if sweeps {
            world.sweepers = [CombatLoopFixture.opponent]
        }
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 2)
        #expect(world.damage[.player] != nil)
        #expect((world.damage[enemy] != nil) == sweeps)
        #expect(world.damage[ally] == nil)
        #expect(world.damage[dead] == nil)
        #expect(world.damage[ghost] == nil)
    }

    @Test func anEngagedActorSwingsWithItsRaceAttack() {
        let (runtime, world) = CombatLoopFixture.session()
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.strikeAngle = 180
        data.knockdown = 25
        world.raceAttacks[CombatLoopFixture.opponent] = [
            RaceAttack(properties: data, event: "attackStart")
        ]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 2)
        #expect(runtime.attackUses[CombatLoopFixture.opponent]?["attackstart"] != nil)
        #expect(world.knockdowns.first?.magnitude == 25)
    }

    /// An actor with a running graph gets the picked entry's own event, and no clip.
    @Test func anActorWithAGraphGetsThePickedAttacksEventInsteadOfAClip() {
        let (runtime, world) = CombatLoopFixture.session()
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.strikeAngle = 180
        world.raceAttacks[CombatLoopFixture.opponent] = [
            RaceAttack(properties: data, event: "AttackStartH2HRight")
        ]
        world.graphActors = [CombatLoopFixture.opponent]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 2)
        #expect(world.actorEvents.contains {
            $0.name == "AttackStartH2HRight" && $0.key == CombatLoopFixture.opponent
        })
        #expect(!world.clips.contains { $0.clip == .attack })
    }

    /// An entry whose event the project has no clips for at the actor's hand types, such as
    /// a mounted or unarmed attack for an actor on foot with a sword, is never picked.
    @Test func anEntryWithoutClipsForTheHandsIsNotPicked() {
        let (runtime, world) = CombatLoopFixture.session()
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.strikeAngle = 180
        world.raceAttacks[CombatLoopFixture.opponent] = [
            RaceAttack(properties: data, event: "attackPowerStart_MC_1HMLeft"),
            RaceAttack(properties: data, event: "attackStart")
        ]
        world.clippedAttackEvents[CombatLoopFixture.opponent] = ["attackstart"]
        world.graphActors = [CombatLoopFixture.opponent]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 4)
        let sent = world.actorEvents.filter { $0.key == CombatLoopFixture.opponent }.map(\.name)
        #expect(sent.contains("attackStart"))
        #expect(!sent.contains("attackPowerStart_MC_1HMLeft"))
    }

    /// The damage the first blow deals. With `movesBehind`, the player steps behind the
    /// opponent once the swing is chosen, which is the pick for a race attack and the
    /// windup for a plain swing.
    private static func firstBlow(attack: RaceAttack.Properties?, movesBehind: Bool) -> Float? {
        let (runtime, world) = CombatLoopFixture.session()
        world.actors = [CombatActorObservation(
            key: CombatLoopFixture.opponent, feet: CombatLoopFixture.closeFeet,
            heading: -.pi / 2, name: "Opponent"
        )]
        world.turnsActors = false
        if let attack {
            world.raceAttacks[CombatLoopFixture.opponent] = [
                RaceAttack(properties: attack, event: "attackStart")
            ]
        }
        CombatLoopFixture.engage(runtime, world)
        func chosen() -> Bool {
            attack == nil ? runtime.behaviors[CombatLoopFixture.opponent]?.phase == .windup
                : runtime.swings.pickedAttacks[CombatLoopFixture.opponent] != nil
        }
        var elapsed: Float = 0
        while !chosen(), elapsed < 10 {
            CombatLoopFixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
            elapsed += CombatLoopRuntime.fixedStepSeconds
        }
        if movesBehind {
            world.player = MeleeAttacker(key: .player, feet: SIMD3(120, 0, 0), facing: 0)
        }
        while runtime.behaviors[CombatLoopFixture.opponent]?.contactCount ?? 0 < 1, elapsed < 10 {
            CombatLoopFixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
            elapsed += CombatLoopRuntime.fixedStepSeconds
        }
        return world.damage[.player]
    }

    /// A swing whose target stepped out of its cone after the pick misses at contact.
    @Test func aBlowLandsOnlyInsideTheStrikeAngleAtContact() {
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.strikeAngle = 30
        #expect(Self.firstBlow(attack: data, movesBehind: false) != nil)
        #expect(Self.firstBlow(attack: data, movesBehind: true) == nil)
    }

    /// A swing without attack data lands only inside the default 35 degree cone.
    @Test func aPlainSwingLandsOnlyInsideTheDefaultCone() {
        #expect(Self.firstBlow(attack: nil, movesBehind: false) != nil)
        #expect(Self.firstBlow(attack: nil, movesBehind: true) == nil)
    }
}
