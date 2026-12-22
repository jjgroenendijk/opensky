// The combat helper rules over a fake `CombatWorld`: hit facts, the hit reaction
// list, danger threats, and the aggro radius reach the readout.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatAssistPartsTests {
    private static let foe = ReferenceKey.generated(7)

    private static func coordinator(_ world: FakeCoordinatorWorld) -> CombatCoordinator {
        CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    /// An attack with no attack data has an attack stagger of 0.
    @Test func aHitReadsItsFactsAndIsListed() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(5, 0, 0))]
        var data = RaceAttack.Properties()
        data.stagger = 0.75
        world.attackDatas[Self.foe] = [CombatGraphNames.attackStart: data]
        let coordinator = Self.coordinator(world)
        let loop = coordinator.loopWorld
        let fromFoe = loop.combatHitFacts(
            from: Self.foe, on: .player, event: CombatGraphNames.attackStart, weaponStagger: 0.5
        )
        #expect(fromFoe.weaponStagger == 0.5 && fromFoe.attackStagger == 0.75)
        #expect(!fromFoe.targetRuns)
        let onFoe = coordinator.meleeWorld.meleeHitFacts(
            on: Self.foe, event: "attackStart", weaponStagger: 0.25
        )
        #expect(onFoe.weaponStagger == 0.25 && onFoe.attackStagger == 0)
        #expect(onFoe.targetReacts && !onFoe.targetBlocks)
        var hit = HitReactionHit()
        hit.facts = onFoe
        let report = HitReactionReport(
            attacker: .player, target: Self.foe, hit: hit, reaction: HitReaction()
        )
        loop.noteCombatHitReaction(report)
        coordinator.meleeWorld.noteHitReaction(report)
        #expect(coordinator.assistReadout.reactions == [report, report])
        #expect(coordinator.assistReadout.autoAim == nil)
    }

    /// The present speed decides for the player and an NPC alike: with walk 80 and run 370,
    /// a target runs from 319.25.
    @Test(arguments: [ReferenceKey.player, .generated(7)])
    func aTargetRunsNearItsRunSpeed(target: ReferenceKey) {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(5, 0, 0))]
        let strikes = Self.coordinator(world).loopWorld.shared.strikes
        let runs = {
            strikes.hitFacts(
                attacker: .generated(9), target: target, event: "bashStart", weaponStagger: 0
            ).targetRuns
        }
        world.calls.presentSpeeds[target] = 400
        #expect(!runs())
        world.calls.walkRunSpeeds[target] = CombatWalkRunSpeeds(walk: 80, run: 370)
        #expect(runs())
        world.calls.presentSpeeds[target] = 319
        #expect(!runs())
        world.calls.presentSpeeds[target] = 320
        #expect(runs())
        world.calls.presentSpeeds[target] = 0
        world.calls.walkRunSpeeds[target] = CombatWalkRunSpeeds(walk: 0, run: 0)
        #expect(!runs())
    }

    /// The attack pick's reads: the race attacks, the Stamina, and the knockdown push.
    @Test func theAttackPickReadsThroughTheLoopWorld() throws {
        let world = FakeCoordinatorWorld()
        let stamina = try #require(ActorValueIdentity.index(named: "Stamina"))
        world.values[Self.foe] = [stamina: 40]
        let loop = Self.coordinator(world).loopWorld
        #expect(loop.combatAttacks(of: Self.foe).isEmpty)
        #expect(loop.combatStamina(of: Self.foe) == 40)
        #expect(loop.combatStamina(of: .player) == nil)
        loop.knockDownCombatTarget(Self.foe, from: .zero, magnitude: 10, staggerMult: 1)
    }

    @Test func autoAimLeavesOutTheMountThePlayerRides() throws {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(1700, 0, -120))]
        world.hostilities[Self.foe] = .hostile
        world.playerViewFOVYRadians = 1.2
        world.playerViewAspect = 16 / 9
        let coordinator = Self.coordinator(world)
        let shooter = ProjectileShooter(
            key: .player, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: true, location: nil
        )
        #expect(coordinator.projectileWorld.projectileAutoAim(from: shooter) == nil)
        let loop = try #require(coordinator.loop)
        loop.startCombat(Self.foe, with: .player)
        CombatLoopFixture.run(loop, seconds: 0.1)
        #expect(coordinator.projectileWorld.projectileAutoAim(from: shooter)?.target.key == Self
            .foe)
        world.playerMount = Self.foe
        #expect(coordinator.projectileWorld.projectileAutoAim(from: shooter) == nil)
    }

    @Test func withoutShotsOrRecordsThereIsNoDangerAndNoRadius() {
        let world = FakeCoordinatorWorld()
        let loop = Self.coordinator(world).loopWorld
        #expect(loop.combatDangerThreats().isEmpty)
        #expect(loop.combatHealth(of: Self.foe) == 100)
        #expect(loop.combatAggroRadius(of: Self.foe) == nil)
        loop.sayCombatWarning(by: Self.foe, to: .player)
        #expect(world.warnings == [[Self.foe, .player]])
    }

    /// A world without gear or player melee gives no shield and no swing, and a bash line
    /// with nothing to say is dropped.
    @Test func aBareWorldHasNoShieldNoPlayerSwingAndNoBashLine() {
        let world = FakeCoordinatorWorld()
        let loop = Self.coordinator(world).loopWorld
        #expect(loop.combatShieldRating(of: Self.foe) == nil)
        loop.sayCombatBash(by: Self.foe, to: .player)
        #expect(world.warnings.isEmpty)
        let melee = loop.combatPlayerMelee()
        #expect(melee == nil || melee?.phase == .idle)
    }

    /// A threat from the actor itself does not count, so its score stays 0.
    @Test func anActorIgnoresItsOwnThreat() {
        let (runtime, world) = CombatLoopFixture.session()
        CombatLoopFixture.engage(runtime, world)
        let key = CombatLoopFixture.opponent
        world.dangerThreats = [
            DangerThreat(
                id: 1,
                source: key,
                position: CombatLoopFixture.closeFeet,
                damage: 100,
                radius: 500
            )
        ]
        CombatLoopFixture.run(runtime, seconds: 0.5)
        #expect(runtime.dangerWatches[key]?.score == 0)
        #expect(!runtime.isRecoiling(key))
        #expect(!runtime.fightsRanged(key))
    }

    @Test func anAimPickKeepsItsTargetAndHand() {
        let target = ProjectileAimCandidate(key: Self.foe, centre: .zero, top: SIMD3(0, 0, 1))
        let pick = ProjectileAimPick(target: target, rightHandIsFree: true)
        #expect(pick.target.key == Self.foe)
        #expect(pick.rightHandIsFree)
    }
}
