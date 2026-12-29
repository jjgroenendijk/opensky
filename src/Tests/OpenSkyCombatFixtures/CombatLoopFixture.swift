// Shared setup for the two combat-loop suites, split to stay under the type
// cap.

@testable import OpenSkyActorsInterface
@testable public import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import simd

@MainActor
public enum CombatLoopFixture {
    public static let opponent = ReferenceKey.generated(1)
    public static let second = ReferenceKey.generated(2)
    /// Inside unarmed reach — `fCombatDistance` is 141 in the synthetic
    /// settings and the machine closes to within 24 of that.
    public static let closeFeet = SIMD3<Float>(60, 0, 0)
    /// Well outside it, so the actor has to walk.
    public static let farFeet = SIMD3<Float>(4000, 0, 0)

    /// One full attack cycle, plus a step of slack.
    public static let cycleSeconds = CombatBehaviorSettings.standard.attackIntervalSeconds
        + CombatBehaviorSettings.standard.windupSeconds
        + CombatBehaviorSettings.standard.recoverySeconds
        + CombatLoopRuntime.fixedStepSeconds

    /// A runtime over one opponent, with the block roll pinned off so a case
    /// that asserts on an attack is not waiting out a guard it did not ask for.
    public static func session(
        weaponDamage: Float = 12,
        feet: SIMD3<Float> = closeFeet,
        blockChance: Float = 0,
        stagger: Float = 0
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let world = FakeCombatWorld()
        world.actors = [CombatActorObservation(key: opponent, feet: feet, name: "Opponent")]
        world.weapons[opponent] = MeleeWeaponProfile(
            damage: weaponDamage, reach: 1, stagger: stagger
        )
        let runtime = CombatLoopRuntime(settings: .synthetic, world: world)
        runtime.behaviorSettings = CombatBehaviorSettings(blockChance: blockChance)
        world.fight = runtime
        return (runtime, world)
    }

    /// Makes `key` hostile and lets it perceive the player, which is the whole
    /// of 16.7's combat entry: no spawn, no designation, no clock.
    public static func engage(
        _ runtime: CombatLoopRuntime,
        _ world: FakeCombatWorld,
        _ key: ReferenceKey = opponent
    ) {
        world.awareness[key] = .detected(at: world.player.feet)
        runtime.setHostility(.hostile, on: key)
    }

    /// Every group lost the player so long ago, and so far away, that it gives up
    /// (docs/skyrim/combat/detection-dialogue.md#when-a-group-drops-a-target).
    public static func losePlayer(_ world: FakeCombatWorld) {
        world.awareness = [:]
        var record = CombatTargetRecord()
        record.phase = .lost
        record.lastKnown = SIMD3(9000, 0, 0)
        record.lostSeconds = 61
        world.groups.records[.player] = record
    }

    /// Advances `runtime` for `seconds`, one fixed step per call.
    ///
    /// One step per call rather than one long delta, because `advance(by:)`
    /// deliberately caps a single call at `maximumStepsPerAdvance` — that is the
    /// stall guard, and driving a two-second fight through it would silently
    /// simulate an eighth of a second.
    public static func run(_ runtime: CombatLoopRuntime, seconds: Float) {
        var elapsed: Float = 0
        while elapsed < seconds {
            runtime.advance(by: CombatLoopRuntime.fixedStepSeconds)
            elapsed += CombatLoopRuntime.fixedStepSeconds
        }
    }
}
