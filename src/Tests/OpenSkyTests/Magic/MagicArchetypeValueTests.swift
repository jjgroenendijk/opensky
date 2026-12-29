// The archetypes that move actor values, over the real actor-value runtime:
// held flags, Absorb, and Accumulate Magnitude. Rules are cited at
// `MagicArchetypeRule`; records are synthetic (`ActiveEffectFixture`).

import Foundation
@testable import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct MagicArchetypeValueTests {
    private typealias Archetype = ActiveEffectFixture.Archetype

    private let npc = ActorValueHolder(
        key: .plugin(name: "base.esm", objectID: 0x800), subject: .generated
    )

    private func runtime() throws -> ActiveEffectRuntime {
        try ActiveEffectFixture.runtime(conditionRegistry: .magicTests).0
    }

    private func entry(_ formID: UInt32, magnitude: Float, duration: UInt32 = 0)
        -> MagicItemEffect
    {
        ActiveEffectFixture.entry(formID, magnitude: magnitude, duration: duration)
    }

    /// Paralysis "will also set the boolean actor value Paralyze to 1", and the
    /// value goes back when the effect ends.
    @Test func paralysisHoldsTheParalysisValueWhileItRuns() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(ActiveEffectFixture.paralyze, magnitude: 0, duration: 1)]
        )
        #expect(runtime.values.value(at: 53, on: .player) == 1)
        #expect(runtime.influence(on: .player).isParalysed)
        step(&runtime, seconds: 1)
        #expect(runtime.values.value(at: 53, on: .player) == 0)
    }

    /// Casting breaks invisibility, which hands the value back.
    @Test func breakingInvisibilityEndsTheEffect() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.invisibility, magnitude: 0, duration: 30)]
        )
        #expect(runtime.values.value(at: 54, on: .player) == 1)
        #expect(runtime.breakConcealment(on: .player) == 1)
        #expect(runtime.values.value(at: 54, on: .player) == 0)
    }

    /// Calm wants Aggression -1 and Frenzy 3. Each adds the share that is missing when it
    /// starts and takes only that share back.
    @Test func calmAndFrenzyEachHoldAShareOfAggression() throws {
        var runtime = try runtime()
        runtime.values.setBase(at: 0, to: 1, on: .player)
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.frenzy, magnitude: 50, duration: 2)]
        )
        #expect(runtime.values.value(at: 0, on: .player) == 3)
        #expect(runtime.influence(on: .player).isFrenzied)
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.calm, magnitude: 50, duration: 4)]
        )
        #expect(runtime.values.value(at: 0, on: .player) == -1)
        #expect(runtime.influence(on: .player).refusesCombat)
        #expect(!runtime.influence(on: .player).isFrenzied)
        step(&runtime, seconds: 2)
        #expect(runtime.values.value(at: 0, on: .player) == -3)
        #expect(runtime.influence(on: .player).isCalmed)
        step(&runtime, seconds: 2)
        #expect(runtime.values.value(at: 0, on: .player) == 1)
    }

    @Test func aFrenzyAfterACalmWinsUntilItEnds() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.calm, magnitude: 50, duration: 4)]
        )
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.frenzy, magnitude: 50, duration: 1)]
        )
        #expect(runtime.influence(on: .player).isFrenzied)
        #expect(!runtime.influence(on: .player).refusesCombat)
        step(&runtime, seconds: 1)
        #expect(runtime.influence(on: .player).isCalmed)
        #expect(runtime.values.value(at: 0, on: .player) == -1)
    }

    /// "Does up to <MAG> damage to the target's attribute, and restores the
    /// caster's attribute by the amount of damage done."
    @Test func absorbMovesHealthFromTargetToCaster() throws {
        var runtime = try runtime()
        runtime.values.damage(.health, by: 50, on: .player)
        runtime.values.damage(.health, by: 90, on: npc)
        runtime.apply(
            [entry(Archetype.absorbHealth, magnitude: 20)],
            fromPlugin: ActiveEffectFixture.pluginName,
            source: ActiveEffectFixture.potionSource,
            caster: .player,
            on: npc
        )
        // Only 10 was there to take, so the caster gains 10.
        #expect(runtime.values.current(of: npc).health == 0)
        #expect(runtime.values.current(of: .player).health == 60)
    }

    /// A timed absorb pays each second, both ways.
    @Test func timedAbsorbPaysEverySecond() throws {
        var runtime = try runtime()
        runtime.values.damage(.health, by: 50, on: .player)
        runtime.apply(
            [entry(Archetype.absorbHealth, magnitude: 5, duration: 2)],
            fromPlugin: ActiveEffectFixture.pluginName,
            source: ActiveEffectFixture.potionSource,
            caster: .player,
            on: npc
        )
        step(&runtime, seconds: 2, over: [.player, npc])
        #expect(abs(runtime.values.current(of: npc).health - 90) < 0.01)
        #expect(abs(runtime.values.current(of: .player).health - 60) < 0.01)
    }

    /// A ward builds at 1.3 × magnitude per second, so magnitude 40 gains 52 a second
    /// and is full after about 0.77 s, then stops at its magnitude.
    @Test func wardBuildsAtTheWardRateUpToItsMagnitude() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAccumulate, magnitude: 40, duration: 5)]
        )
        #expect(runtime.values.value(at: Archetype.wardPower, on: .player) == 0)
        step(&runtime, steps: 30)
        let half = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(half - 26) < 0.01)
        step(&runtime, steps: 16)
        let full = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(full - 39.87) < 0.01)
        step(&runtime, steps: 1)
        #expect(runtime.values.value(at: Archetype.wardPower, on: .player) == 40)
        // The ward lasts 5 s; after it ends, its Ward Power goes back.
        step(&runtime, seconds: 5)
        #expect(runtime.values.value(at: Archetype.wardPower, on: .player) == 0)
    }

    /// Two wards stop at the ward cap, the largest magnitude among them, not at their sum.
    /// When the strong one ends, the weak one builds back to its own magnitude.
    @Test func twoWardsStopAtTheStrongestMagnitude() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAccumulate, magnitude: 20, duration: 5)]
        )
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAccumulate, magnitude: 60, duration: 2)]
        )
        #expect(runtime.wardCap(of: .player) == 60)
        step(&runtime, seconds: 1)
        let both = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(both - 60) < 0.01)
        step(&runtime, seconds: 2)
        #expect(runtime.wardCap(of: .player) == 20)
        let weak = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(weak - 20) < 0.01)
    }

    /// The step is checked against the current value, so another change that lifts Ward
    /// Power above the cap is pulled back down, and the ward's own total goes below 0.
    @Test func aWardPullsAValueAboveItsCapDown() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAccumulate, magnitude: 20, duration: 5)]
        )
        step(&runtime, seconds: 1)
        runtime.values.addModifier(30, to: .temporary, at: Archetype.wardPower, on: .player)
        step(&runtime, steps: 1)
        let held = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(held - 20) < 0.01)
        let ward = try #require(runtime.active(on: .player).first?.values.first?.applied)
        #expect(abs(ward + 10) < 0.01)
    }

    /// The last ward to end clears any damage left on Ward Power.
    @Test func theLastWardClearsWardPowerDamage() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAccumulate, magnitude: 40, duration: 2)]
        )
        step(&runtime, seconds: 1)
        runtime.values.damage(at: Archetype.wardPower, by: 15, on: .player)
        #expect(runtime.values.value(at: Archetype.wardPower, on: .player) == 25)
        step(&runtime, seconds: 1)
        #expect(runtime.values.value(at: Archetype.wardPower, on: .player) == 0)
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAccumulate, magnitude: 40, duration: 2)]
        )
        step(&runtime, seconds: 1)
        #expect(runtime.values.value(at: Archetype.wardPower, on: .player) == 40)
    }

    /// Without bit 30 the rate figure applies at once, and the end takes away nothing.
    @Test func aWardWithoutBit30AppliesAtOnceAndStays() throws {
        var runtime = try runtime()
        ActiveEffectFixture.apply(
            &runtime, [entry(Archetype.wardAtOnce, magnitude: 40, duration: 1)]
        )
        let held = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(held - 52) < 0.01)
        step(&runtime, seconds: 2)
        let after = try #require(runtime.values.value(at: Archetype.wardPower, on: .player))
        #expect(abs(after - 52) < 0.01)
    }

    // MARK: - Helpers

    private func step(
        _ runtime: inout ActiveEffectRuntime,
        seconds: Int,
        over holders: [ActorValueHolder] = [.player]
    ) {
        let steps = Int((Double(seconds) / ActiveEffectRuntime.fixedStepSeconds).rounded())
        step(&runtime, steps: steps, over: holders)
    }

    private func step(
        _ runtime: inout ActiveEffectRuntime,
        steps: Int,
        over holders: [ActorValueHolder] = [.player]
    ) {
        for _ in 0 ..< steps {
            runtime.step(over: holders)
        }
    }
}
