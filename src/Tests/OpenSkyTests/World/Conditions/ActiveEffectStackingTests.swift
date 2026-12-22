// The active-effect runtime, second half: condition gating, the two stacking
// rules, dispel, `HasMagicEffect`, and modifiers set up again after a load.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActiveEffectStackingTests {
    private func runtime() throws -> (ActiveEffectRuntime, WorldStateStore) {
        try ActiveEffectFixture.runtime(conditionRegistry: .standard)
    }

    // MARK: - Conditions

    /// An entry whose CTDA list evaluates false applies nothing and is counted.
    @Test func conditionGatedEntryIsSkippedAndCounted() throws {
        var (runtime, _) = try runtime()
        let stored = ActiveEffectFixture.apply(&runtime, [
            ActiveEffectFixture.entry(
                ActiveEffectFixture.restoreHealth,
                magnitude: 25,
                conditions: falseConditionList()
            )
        ])
        #expect(stored.isEmpty)
        #expect(runtime.values.current(of: .player).health == 100)
        #expect(runtime.tally.conditionSkipped == 1)
    }

    /// An unconditioned entry applies, which is what an empty list means.
    @Test func unconditionedEntryApplies() throws {
        var (runtime, _) = try runtime()
        runtime.values.damage(.health, by: 30, on: .player)
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(ActiveEffectFixture.restoreHealth, magnitude: 10)]
        )
        #expect(runtime.values.current(of: .player).health == 80)
        #expect(runtime.tally.conditionSkipped == 0)
    }

    // MARK: - Stacking

    /// Two applications of the same effect without No Recast are two effects.
    @Test func sameEffectStacksTwiceByDefault() throws {
        var (runtime, _) = try runtime()
        let first = ActiveEffectFixture.apply(&runtime, [
            ActiveEffectFixture.entry(
                ActiveEffectFixture.fortifyResistFire,
                magnitude: 20,
                duration: 10
            )
        ])
        let second = ActiveEffectFixture.apply(&runtime, [
            ActiveEffectFixture.entry(
                ActiveEffectFixture.fortifyResistFire,
                magnitude: 20,
                duration: 10
            )
        ])
        #expect(runtime.active(on: .player).count == 2)
        #expect(first[0].sequence != second[0].sequence)
        #expect(runtime.values.entry(at: ActorValueIndex.resistFire, on: .player)?
            .temporary == 40)
    }

    /// Applies a peak modifier over resist fire from its own spell.
    private func applyPeak(
        _ magnitude: Float, seconds: UInt32, spell: UInt32, to runtime: inout ActiveEffectRuntime
    ) {
        runtime.apply(
            [ActiveEffectFixture.entry(
                ActiveEffectFixture.peakResist, magnitude: magnitude, duration: seconds
            )],
            fromPlugin: ActiveEffectFixture.pluginName,
            source: ActiveEffectSource(
                kind: .spell, record: .plugin(name: "base.esm", objectID: spell)
            ),
            caster: .player,
            on: .player
        )
    }

    private func resistFire(_ runtime: ActiveEffectRuntime) -> Float? {
        runtime.values.entry(at: ActorValueIndex.resistFire, on: .player)?.temporary
    }

    /// Of two peak modifiers with one keyword and one value only the stronger acts. The
    /// weaker stays, its time runs on, and it takes over when the stronger ends.
    @Test func theWeakerPeakWaitsAndTakesOver() throws {
        var (runtime, _) = try runtime()
        applyPeak(10, seconds: 20, spell: 0x51, to: &runtime)
        applyPeak(25, seconds: 2, spell: 0x52, to: &runtime)
        #expect(runtime.active(on: .player).count == 2)
        #expect(resistFire(runtime) == 25)

        // A weaker one arriving afterwards waits too.
        applyPeak(5, seconds: 20, spell: 0x53, to: &runtime)
        #expect(runtime.active(on: .player).count == 3)
        #expect(resistFire(runtime) == 25)
        #expect(runtime.tally.peakStackResolved == 2)

        step(&runtime, seconds: 2)
        #expect(resistFire(runtime) == 10)
        #expect(abs((runtime.active(on: .player).first?.elapsed ?? 0) - 2) < 0.01)
        runtime.dispelAll(on: .player)
        #expect(resistFire(runtime) == 0)
    }

    /// The time of a waiting peak runs on, so it can end without acting again.
    @Test func aWaitingPeakCanEndWhileItWaits() throws {
        var (runtime, _) = try runtime()
        applyPeak(10, seconds: 2, spell: 0x51, to: &runtime)
        applyPeak(25, seconds: 4, spell: 0x52, to: &runtime)
        step(&runtime, seconds: 3)
        #expect(runtime.active(on: .player).count == 1)
        #expect(resistFire(runtime) == 25)
        step(&runtime, seconds: 2)
        #expect(resistFire(runtime) == 0)
    }

    @Test func theSameSpellByTheSameCasterReplacesItsOlderCast() throws {
        var (runtime, _) = try runtime()
        applyPeak(10, seconds: 20, spell: 0x51, to: &runtime)
        step(&runtime, seconds: 1)
        applyPeak(10, seconds: 20, spell: 0x51, to: &runtime)
        #expect(runtime.active(on: .player).count == 1)
        #expect(runtime.active(on: .player).first?.elapsed == 0)
        #expect(resistFire(runtime) == 10)
    }

    /// No Recast: the effect cannot be applied again while it is running.
    @Test func noRecastEffectRefusesASecondApplication() throws {
        let file = try ActiveEffectFixture.plugin(records: [
            ActiveEffectFixture.magicEffect(
                formID: 0x30, editorID: "NoRecast", name: "No Recast",
                data: ActiveEffectFixture.data(
                    flags: [.recover, .noRecast], archetype: 0,
                    primaryValue: ActorValueIndex.resistFire
                )
            )
        ])
        let store = WorldStateStore()
        let values = ActorValueRuntime(
            store: store,
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(repeating: 100),
                    regenPercentPerSecond: .zero
                )
            )
        )
        var runtime = ActiveEffectRuntime(
            values: values,
            effects: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            conditions: ConditionContext(functions: .standard)
        )
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(0x30, magnitude: 10, duration: 10)]
        )
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(0x30, magnitude: 10, duration: 10)]
        )
        #expect(runtime.active(on: .player).count == 1)
        #expect(runtime.tally.recastRefused == 1)
    }

    // MARK: - Dispel and reload

    /// Dispelling hands the modifier slot back exactly as expiry does.
    @Test func dispelRemovesEffectsAndReleasesTheirModifiers() throws {
        var (runtime, _) = try runtime()
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(
                ActiveEffectFixture.fortifyResistFire,
                magnitude: 20,
                duration: 60
            )]
        )
        #expect(runtime.dispelAll(on: .player) == 1)
        #expect(runtime.active(on: .player).isEmpty)
        #expect(runtime.values.entry(at: ActorValueIndex.resistFire, on: .player)?
            .temporary == 0)
        #expect(runtime.tally.dispelled == 1)
    }

    /// `HasMagicEffect`'s shape answers off the component.
    @Test func hasMagicEffectAnswersWhileTheEffectRuns() throws {
        var (runtime, _) = try runtime()
        let key = ReferenceKey.plugin(
            name: ActiveEffectFixture.pluginName.lowercased(),
            objectID: ActiveEffectFixture.fortifyResistFire
        )
        #expect(runtime.hasMagicEffect(key, on: .player) == false)
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(
                ActiveEffectFixture.fortifyResistFire,
                magnitude: 5,
                duration: 1
            )]
        )
        #expect(runtime.hasMagicEffect(key, on: .player))
        step(&runtime, seconds: 1)
        #expect(runtime.hasMagicEffect(key, on: .player) == false)
    }

    /// A load restores the effect list but not the temporary modifier, which
    /// the runtime re-establishes from what each effect says it owns.
    @Test func reestablishRebuildsTheTemporarySlotAfterALoad() throws {
        var (runtime, store) = try runtime()
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(
                ActiveEffectFixture.fortifyResistFire,
                magnitude: 20,
                duration: 60
            )]
        )
        let effects = try #require(
            store.component(ActiveEffectState.self, for: ReferenceKey.player)
        )
        // The save drops the temporary modifier on purpose, so simulate the
        // reload by clearing it and keeping the effect list.
        store.set(ActorValueState(current: ActorValues(repeating: 100)), for: .player)
        store.set(effects, for: .player)
        #expect(runtime.values.entry(at: ActorValueIndex.resistFire, on: .player)?
            .temporary == 0)

        #expect(runtime.reestablishModifiers(on: .player) == 1)
        #expect(runtime.values.entry(at: ActorValueIndex.resistFire, on: .player)?
            .temporary == 20)
    }

    /// Regeneration rewrites the actor-value component sixty times a second and
    /// must not drop the general table an effect is holding a modifier in.
    @Test func regenerationDoesNotDropAHeldModifier() throws {
        let store = WorldStateStore()
        let values = ActorValueRuntime(
            store: store,
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(repeating: 100),
                    regenPercentPerSecond: ActorValues(repeating: 10)
                )
            )
        )
        let file = try ActiveEffectFixture.plugin(records: ActiveEffectFixture.effectRecords)
        var runtime = ActiveEffectRuntime(
            values: values,
            effects: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            conditions: ConditionContext(functions: .standard)
        )
        values.damage(.health, by: 50, on: .player)
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(
                ActiveEffectFixture.fortifyResistFire,
                magnitude: 20,
                duration: 60
            )]
        )
        values.stepRegeneration(over: [.player])
        #expect(values.entry(at: ActorValueIndex.resistFire, on: .player)?.temporary == 20)
    }

    // MARK: - Helpers

    /// Advances `seconds` in whole fixed steps.
    private func step(_ runtime: inout ActiveEffectRuntime, seconds: Int) {
        let steps = Int((Double(seconds) / ActiveEffectRuntime.fixedStepSeconds).rounded())
        for _ in 0 ..< steps {
            runtime.step(over: [.player])
        }
    }

    /// One condition this engine cannot answer, which is a reason-tagged false
    /// and therefore a skipped entry.
    private func falseConditionList() -> ConditionList {
        var list = ConditionList()
        // `GetIsID(base) == 1` with no reference index behind the context: the
        // documented reason-tagged false, which is what a skipped entry is.
        _ = try? list.decode(field: ConditionEvaluatorFixture.field(
            comparisonValue: Float(1).bitPattern,
            functionIndex: 72,
            parameter1: 0x0000_0001
        ))
        return list
    }
}
