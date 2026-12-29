// The effects frame step drops the race looks of actors that left and draws no extra models
// while nothing flies or burns; a spell hit without a session shows nothing.

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct EffectsFrameLooksTests {
    private let host = CombatHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private func adapter() -> EffectsWorldAdapter {
        EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    @Test func anActorThatLeftLosesItsRaceLooks() {
        let effects = adapter()
        effects.frameLooks.raceChecked = [Self.actor: nil]
        effects.frameLooks.attachRaceEffects { _ in nil }
        #expect(host.fakeEffects.detachAllCalls == [Self.actor])
        #expect(effects.frameLooks.raceChecked.isEmpty)
    }

    @Test func nothingInFlightDrawsNoExtraModels() {
        #expect(adapter().frameLooks.extraModels().isEmpty)
    }

    @Test func theWeatherEffectsChangeOnlyWhereTheSkyAsks() {
        let effects = adapter()
        effects.frames.showWeatherEffects([FormID(1), FormID(2)])
        effects.frames.showWeatherEffects([FormID(2), FormID(3)])
        let calls = host.fakeEffects.showWeatherEffectCalls
        #expect(Set(calls.filter(\.shown).map(\.effect)) == [FormID(1), FormID(2), FormID(3)])
        #expect(calls.filter(\.shown).count == 3)
        #expect(calls.filter { !$0.shown }.map(\.effect) == [FormID(1)])
        #expect(effects.frames.state.weatherEffects == [FormID(2), FormID(3)])
    }

    /// After a load the effect of the weather starts again, also one that ran before, and an
    /// effect that the weather no longer names starts nothing.
    @Test func aLoadStartsTheWeathersEffectAgain() {
        let effects = adapter()
        effects.frames.showWeatherEffects([FormID(1), FormID(2)])
        effects.removeWeatherEffects()
        #expect(host.fakeEffects.removeWeatherEffectsCallCount == 1)
        host.fakeEffects.showWeatherEffectCalls = []
        effects.frames.showWeatherEffects([FormID(1)])
        effects.frames.showWeatherEffects([FormID(1)])
        #expect(host.fakeEffects.showWeatherEffectCalls.map(\.effect) == [FormID(1)])
        #expect(host.fakeEffects.showWeatherEffectCalls.map(\.shown) == [true])
    }

    @Test func withoutASessionThePlayerHasNoBoneSegments() {
        #expect(adapter().effectBoneSegments(of: .player) == nil)
        #expect(adapter().effectBoneSegments(of: Self.actor) == nil)
    }

    @Test func withoutASessionASpellHitShowsNothing() {
        let payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x30), sourcePlugin: "base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: nil, name: "Flames"
        )
        let event = SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: Self.actor)]), links: []
        )
        adapter().handleSpellHit(event)
        #expect(host.fakeEffects.handleSpellHitCalls.isEmpty)
    }
}
