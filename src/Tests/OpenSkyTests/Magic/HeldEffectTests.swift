// A held concentration spell renews one effect instead of adding another.
// Rules: docs/skyrim/magic/held-spells.md.

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import Testing

@MainActor
struct HeldEffectTests {
    private func runtime() throws -> ActiveEffectRuntime {
        try ActiveEffectFixture.runtime(conditionRegistry: .magicTests).0
    }

    private func hit(
        _ runtime: inout ActiveEffectRuntime, _ effect: UInt32, magnitude: Float = 8,
        duration: UInt32 = 1, by cast: HeldCast, isDual: Bool = false
    ) {
        runtime.application.held = cast
        runtime.application.isDualCast = isDual
        defer { runtime.application = MagicApplicationContext() }
        ActiveEffectFixture.apply(
            &runtime,
            [ActiveEffectFixture.entry(effect, magnitude: magnitude, duration: duration)]
        )
    }

    private func flame(_ hand: SpellHand) -> HeldCast {
        HeldCast(hand: hand, bound: .time, dualFactor: 2)
    }

    private func step(_ runtime: inout ActiveEffectRuntime, seconds: Float) {
        for _ in 0 ..< Int((seconds * 60).rounded()) {
            runtime.step(over: [.player])
        }
    }

    private func health(_ runtime: ActiveEffectRuntime) -> Float {
        runtime.values.current(of: .player).health
    }

    /// Hits for one second and then one second more: the damage per second counts once.
    @Test func hitsOfOneHandRenewOneEffect() throws {
        var runtime = try runtime()
        for _ in 0 ..< 4 {
            hit(&runtime, ActiveEffectFixture.damageHealth, by: flame(.right))
            #expect(runtime.active(on: .player).count == 1)
            step(&runtime, seconds: 0.25)
        }
        #expect(runtime.active(on: .player).first?.held?.renewals == 3)
        #expect(abs(health(runtime) - 92) < 0.05)
        step(&runtime, seconds: 1)
        #expect(abs(health(runtime) - 86) < 0.05, "0.75 s are left after the last hit")
        #expect(runtime.active(on: .player).isEmpty)
    }

    @Test func eachHandHoldsItsOwnDamage() throws {
        var runtime = try runtime()
        for _ in 0 ..< 2 {
            hit(&runtime, ActiveEffectFixture.damageHealth, by: flame(.right))
            hit(&runtime, ActiveEffectFixture.damageHealth, by: flame(.left))
        }
        #expect(runtime.active(on: .player).count == 2)
        step(&runtime, seconds: 1)
        #expect(abs(health(runtime) - 84) < 0.05)
    }

    /// Going from one hand to a dual cast doubles the running damage, and back halves it.
    @Test func aDualCastChangesTheRunningMagnitude() throws {
        var runtime = try runtime()
        hit(&runtime, ActiveEffectFixture.damageHealth, by: flame(.right))
        hit(&runtime, ActiveEffectFixture.damageHealth, by: flame(.right), isDual: true)
        #expect(runtime.active(on: .player).first?.peakMagnitude == 16)
        hit(&runtime, ActiveEffectFixture.damageHealth, by: flame(.right))
        #expect(runtime.active(on: .player).first?.peakMagnitude == 8)
        hit(&runtime, ActiveEffectFixture.fortifyResistFire, by: flame(.right))
        hit(&runtime, ActiveEffectFixture.fortifyResistFire, by: flame(.right), isDual: true)
        #expect(runtime.active(on: .player).last?.peakMagnitude == 8, "it recovers")
    }

    /// A self spell ends with its cast, whatever its duration says.
    @Test func anEffectBoundToItsCastEndsWithIt() throws {
        var runtime = try runtime()
        let cast = HeldCast(hand: .right, bound: .cast, dualFactor: 2)
        var goesOn = true
        runtime.castGoesOn = { _, _ in goesOn }
        runtime.values.damage(.health, by: 60, on: .player)
        hit(&runtime, ActiveEffectFixture.restoreHealth, magnitude: 10, duration: 0, by: cast)
        hit(&runtime, ActiveEffectFixture.fortifyResistFire, duration: 1, by: cast)
        #expect(health(runtime) == 40, "nothing at the start")
        step(&runtime, seconds: 2)
        #expect(abs(health(runtime) - 60) < 0.05)
        #expect(runtime.active(on: .player).count == 2)
        goesOn = false
        step(&runtime, seconds: 1.0 / 60)
        #expect(runtime.active(on: .player).isEmpty)
        #expect(runtime.values.entry(at: ActorValueIndex.resistFire, on: .player)?.temporary == 0)
    }

    /// Without a duration or a taper an aimed effect lives and pays for one step.
    @Test func anAimedEffectWithoutADurationLivesForOneStep() throws {
        var runtime = try runtime()
        hit(
            &runtime,
            ActiveEffectFixture.damageHealth,
            magnitude: 60,
            duration: 0,
            by: flame(.right)
        )
        #expect(health(runtime) == 100)
        step(&runtime, seconds: 1.0 / 60)
        #expect(abs(health(runtime) - 99) < 0.001)
        #expect(runtime.active(on: .player).isEmpty)
    }

    /// Equal entries are one entry. Others with the same effect and area count up.
    @Test func entriesAreNumberedByValue() {
        let weak = ActiveEffectFixture.entry(1, magnitude: 5)
        let strong = ActiveEffectFixture.entry(1, magnitude: 9)
        let other = ActiveEffectFixture.entry(2, magnitude: 5)
        let marks = HeldEntry.numbering([weak, strong, weak, other])
        #expect(marks.map(\.place) == [0, 1, 0, 0])
    }

    /// Damage to Magicka is cut to what is left; Health is not.
    @Test func oneTimeDamageIsCutToWhatIsLeft() throws {
        let runtime = try runtime()
        func cut(_ index: Int32, isConditional: Bool = false) -> Float? {
            let application = MagicEffectApplication(
                effect: .player, archetype: .valueModifier, rule: .actorValues, mode: .perSecond,
                isDetrimental: true, duration: 0,
                values: [ActiveEffectValue(index: index, magnitude: 400)],
                stackKeyword: nil, refusesRecast: false
            )
            return runtime.cuttingOneTimeDamage(
                of: application, isConditional: isConditional, on: .player
            ).values.first?.magnitude
        }
        #expect(cut(25) == 100)
        #expect(cut(25, isConditional: true) == 400)
        #expect(cut(24) == 400)
    }
}
