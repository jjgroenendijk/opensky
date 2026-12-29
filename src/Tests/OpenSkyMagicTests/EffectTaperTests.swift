// The MGEF taper from docs/skyrim/magic/active-effects.md, Tapering: the share after the duration,
// the payouts it gives, and the planner reading it from the record.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct EffectTaperTests {
    private let taper = EffectTaper(weight: 0.5, curve: 1, duration: 4)

    @Test func theShareFallsAlongTheCurve() {
        #expect(taper.share(left: 4) == 1)
        #expect(taper.share(left: 3) == 0.375)
        #expect(taper.share(left: 2) == 0.25)
        #expect(taper.share(left: 0) == 0)
        #expect(EffectTaper.none.share(left: 1) == 1)
        #expect(EffectTaper(weight: 0.5, curve: 0, duration: 4).share(left: 0) == 0.5)
        let growing = EffectTaper(weight: 1, curve: -1, duration: 4)
        #expect(growing.share(left: 2) == 2)
        #expect(EffectTaper(weight: .nan, curve: .infinity, duration: -3) == .none)
    }

    private func damage(duration: Float, taper: EffectTaper) -> ActiveEffect {
        ActiveEffect(
            sequence: 1,
            source: ActiveEffectSource(kind: .spell, record: .player),
            effect: .player,
            mode: .perSecond,
            isDetrimental: true,
            duration: duration,
            taper: taper,
            values: [ActiveEffectValue(index: 24, magnitude: 10)]
        )
    }

    /// Adds the payouts of every step until the effect ends.
    private func paid(by effect: ActiveEffect, step: Float) -> Float {
        var (moved, total) = (effect, Float(0))
        while !moved.isExpired {
            let next = moved.advanced(by: step)
            total += next.payout(since: moved, over: step)
            moved = next
        }
        return total
    }

    @Test func aTaperedEffectLivesLongerAndPaysLess() {
        let effect = damage(duration: 5, taper: taper)
        #expect(effect.lifetime == 9)
        #expect(effect.remaining == 9)
        let half = effect.advanced(by: 0.5)
        #expect(half.payout(since: effect, over: 0.5) == 0.5)
        let late = (0 ..< 13).reduce(effect) { moved, _ in moved.advanced(by: 0.5) }
        // At 7 s, 2 of the 4 taper seconds are left.
        #expect(late.advanced(by: 0.5).payout(since: late, over: 0.5) == 0.125)
        #expect(!late.isExpired)
        #expect(late.advanced(by: 3).isExpired)
    }

    /// Without a taper the steps pay exactly the magnitude times the duration.
    @Test func thePayoutsAddUpToTheDuration() {
        #expect(abs(paid(by: damage(duration: 10, taper: .none), step: 1 / 60) - 10) < 0.001)
    }

    /// Firebolt's burn at 60 frames per second: a little less than the integral of 0.1.
    @Test func aBurnPaysItsShareAtTheEndOfEachStep() {
        let burn = EffectTaper(weight: 0.3, curve: 2, duration: 1)
        let total = paid(by: damage(duration: 0, taper: burn), step: 1 / 60)
        #expect(abs(total - 0.0975) < 0.0005)
    }

    @Test func thePlannerReadsTheTaperFromTheRecord() throws {
        let record = ActiveEffectFixture.magicEffect(
            formID: 0x30, editorID: "TaperedDamage", name: "Tapered Damage",
            data: ActiveEffectFixture.data(
                flags: [.detrimental], archetype: 0, primaryValue: 24,
                taperWeight: 0.5, taperCurve: 1, taperDuration: 4
            )
        )
        let file = try ActiveEffectFixture.plugin(records: [record])
        let store = MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)])
        let resolved = try #require(store.effect(
            ResolvedFormID(plugin: ActiveEffectFixture.pluginName, objectID: 0x30)
        ))
        let outcome = MagicEffectPlanner.plan(
            effect: resolved,
            entry: MagicItemEffect(
                effect: FormID(0x30), magnitude: 10, area: 0, duration: 0,
                conditions: ConditionList()
            )
        )
        guard case let .apply(application) = outcome else {
            Issue.record("expected an application, got \(outcome)")
            return
        }
        #expect(application.taper == taper)
        #expect(!application.isInstant)
        #expect(application.hitsAtOnce)
    }
}
