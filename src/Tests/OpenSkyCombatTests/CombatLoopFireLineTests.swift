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
    private static let bolt = CombatMagicFixture.bolt()

    private static func caster(
        _ item: CombatMagicItem
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(600, 0, 0))
        var style = CombatStyleTuning.neutral
        style.offensiveMultiplier = 1
        world.styles[caster] = style
        world.weapons[caster] = .unarmed
        world.magic.give([item], magicka: 100, to: caster)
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
        let (runtime, world) = Self.caster(Self.bolt)
        world.linesAreBlocked = true
        #expect(Self.run(runtime) { !world.fireLines.isEmpty })
        CombatLoopFixture.run(runtime, seconds: 3)
        #expect(world.magic.releases.isEmpty)
        #expect(world.fireLines.first?.weapon == .spell(Self.bolt.spell))
        #expect(world.fireLines.first?.aimsNormally == false)
        #expect(world.fireLines.last?.aimsNormally == true)

        world.linesAreBlocked = false
        #expect(Self.run(runtime) { !world.magic.releases.isEmpty })
        #expect(runtime.castAimsNormally(by: Self.caster))
        #expect(!runtime.castAimsNormally(by: .player))
    }

    /// A caster that faces away turns before its line is tested.
    @Test func aCasterTurnsToItsTargetBeforeTheRelease() {
        let (runtime, world) = Self.caster(Self.bolt)
        world.turnsActors = false
        CombatLoopFixture.run(runtime, seconds: 8)
        #expect(!world.magic.begins.isEmpty)
        #expect(world.magic.releases.isEmpty)
        #expect(world.turns[Self.caster] == world.player.feet)
        world.turnsActors = true
        #expect(Self.run(runtime) { !world.magic.releases.isEmpty })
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
