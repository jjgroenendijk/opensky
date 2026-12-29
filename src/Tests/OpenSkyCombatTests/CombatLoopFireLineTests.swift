// A held shot and a charged spell wait for a free line of fire
// (docs/skyrim/combat/archery.md#the-line-of-fire).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatLoopFireLineTests {
    private static let caster = CombatLoopFixture.opponent
    private static let fireball = CombatSpellOption(
        spell: .generated(40), cost: 10, range: 2000, chargeSeconds: 0.5
    )

    private static func caster(
        _ option: CombatSpellOption
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(600, 0, 0))
        runtime.behaviorSettings = CombatBehaviorSettings(blockChance: 0, castChance: 1)
        world.casting[caster] = CombatCastingProfile(magicka: 100, options: [option])
        CombatLoopFixture.engage(runtime, world)
        return (runtime, world)
    }

    /// Runs steps until `condition` holds. False when ten seconds pass first.
    private static func run(_ runtime: CombatLoopRuntime, until condition: () -> Bool) -> Bool {
        for _ in 0 ..< 600 where !condition() {
            CombatLoopFixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        }
        return condition()
    }

    @Test func aBlockedSpellStaysChargedAndThenAimsAtTheNormalPoint() {
        let (runtime, world) = Self.caster(Self.fireball)
        world.linesAreBlocked = true
        #expect(Self.run(runtime) { !world.fireLines.isEmpty })
        CombatLoopFixture.run(runtime, seconds: 2)
        #expect(world.castReleases.isEmpty)
        #expect(world.fireLines.first?.weapon == .spell(Self.fireball.spell))
        #expect(world.fireLines.first?.aimsNormally == false)
        #expect(world.fireLines.last?.aimsNormally == true)

        world.linesAreBlocked = false
        #expect(Self.run(runtime) { !world.castReleases.isEmpty })
        #expect(runtime.castAimsNormally(by: Self.caster))
        #expect(!runtime.castAimsNormally(by: .player))

        // The next cast starts without the state.
        let begins = world.castBegins.count
        #expect(Self.run(runtime) { world.castBegins.count > begins })
        #expect(!runtime.castAimsNormally(by: Self.caster))
        runtime.retireBehavior(of: Self.caster)
        #expect(runtime.archers.castChecks.isEmpty)
    }

    /// A caster that faces away turns before its line is tested.
    @Test func aCasterTurnsToItsTargetBeforeTheRelease() {
        let (runtime, world) = Self.caster(Self.fireball)
        world.turnsActors = false
        CombatLoopFixture.run(runtime, seconds: 8)
        #expect(!world.castBegins.isEmpty)
        #expect(world.castReleases.isEmpty)
        #expect(world.turns[Self.caster] == world.player.feet)
        #expect(world.fireLines.isEmpty)
        world.turnsActors = true
        #expect(Self.run(runtime) { !world.castReleases.isEmpty })
    }

    /// A concentration spell is under way when its line is tested, so its end does not wait.
    @Test func aConcentrationSpellEndsWithoutTheTest() {
        let (runtime, world) = Self.caster(CombatSpellOption(
            spell: .generated(41), cost: 10, range: 2000, isConcentration: true
        ))
        world.linesAreBlocked = true
        #expect(Self.run(runtime) { !world.castReleases.isEmpty })
        #expect(world.fireLines.isEmpty)
    }

    @Test func aBlockedArrowStaysAtFullDrawAndKeepsItsAimPoint() {
        let (runtime, world) = CombatLoopFixture.session()
        let archer = CombatActorObservation(
            key: Self.caster, feet: .zero,
            heading: CombatActorObservation.heading(fromYaw: 0)
        )
        let target = MeleeTarget(key: .player, feet: SIMD3(1000, 0, 0))
        let bow = MeleeWeaponProfile(damage: 8, reach: 1, handType: .bow)
        runtime.archers.firingHolds[archer.key] = RangedFiringHold()
        let drive = CombatLoopRuntime.BehaviorStrikes(owner: runtime)
        world.linesAreBlocked = true
        // The longest hold and the time a line stays blocked are 1.5 s each.
        for _ in 0 ..< 240 {
            drive.holdFire(of: archer, at: target, bow: bow, world: world)
        }
        #expect(world.arrowShots.isEmpty)
        #expect(world.fireLines.first?.weapon == .bow(bow))
        world.linesAreBlocked = false
        for _ in 0 ..< 20 {
            drive.holdFire(of: archer, at: target, bow: bow, world: world)
        }
        #expect(world.arrowShots.count == 1)
        #expect(world.arrowShots.first?.aimsNormally == true)
    }

    /// Whom the shooter's group fights: its targets and its attackers, but no ally.
    @Test func theGroupsTargetsMayStandInTheWay() {
        let (runtime, _) = CombatLoopFixture.session()
        let (wolf, bear, guardKey) = (
            ReferenceKey.generated(20), ReferenceKey.generated(21), ReferenceKey.generated(22)
        )
        for key in [Self.caster, CombatLoopFixture.second, wolf, bear, guardKey] {
            var machine = CombatBehaviorMachine(seed: 1)
            _ = machine.step(seconds: 0.1, inputs: CombatBehaviorFixture.inputs(isForced: true))
            #expect(machine.isEngaged)
            runtime.behaviors[key] = machine
        }
        runtime.targets = [
            Self.caster: wolf, CombatLoopFixture.second: wolf, bear: CombatLoopFixture.second,
            guardKey: .generated(23)
        ]
        #expect(runtime.groupTargets(of: Self.caster) == [wolf, bear])
        runtime.playerListers = [CombatLoopFixture.second]
        #expect(runtime.groupTargets(of: Self.caster) == [wolf, bear, .player])
        // Two fighters of one commander form a group, with the foes of that commander.
        runtime.commanders = [Self.caster: .player, guardKey: .player]
        runtime.playerListers = []
        runtime.targets[bear] = .player
        #expect(runtime.groupTargets(of: Self.caster) == [wolf, .generated(23), bear])
    }
}
