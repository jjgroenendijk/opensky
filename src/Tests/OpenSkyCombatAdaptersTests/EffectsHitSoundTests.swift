// A spell's On Hit sound plays once, or, for an Effects Persist effect, plays on the actor
// until the effect ends and then stops.

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct EffectsHitSoundTests {
    private let host = CombatHost()
    private let director = FakeWorldAudioSoundDirectorPort()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let sound = FormID(0x40)

    private func adapter() -> EffectsWorldAdapter {
        let session = FakeGameSessionPort()
        session.imageSpaceValue = ImageSpaceState()
        session.audio.soundDirector = director
        host.gameSession = session
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: SIMD3(1, 2, 3)
        )
        return EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    private func hit(persists: Bool) -> SpellHitEvent {
        let payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x30), sourcePlugin: "base.esm",
            caster: .player, entries: [], isHostile: false, ignoresResistance: false,
            projectile: nil, name: "Courage"
        )
        var link = SpellHitEffectLinks(plugin: "base.esm", duration: 2)
        link.hitSound = Self.sound
        link.persists = persists
        return SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: Self.actor)]),
            links: [link]
        )
    }

    @Test func anInstantHitSoundPlaysOnceAtTheActor() {
        adapter().handleSpellHit(hit(persists: false))
        #expect(director.forcePlaySoundCalls.map(\.position) == [SIMD3(1, 2, 3)])
        #expect(director.playSoundCalls.isEmpty)
    }

    @Test func aLastingHitSoundRestartsOnANewHitAndStopsWhenTheEffectEnds() {
        let effects = adapter()
        effects.handleSpellHit(hit(persists: true))
        effects.handleSpellHit(hit(persists: true))
        #expect(director.playSoundCalls.map(\.source) == [Self.actor, Self.actor])
        #expect(director.stopSoundCalls.count == 1)
        effects.frames.stopEndedHitSounds(1)
        #expect(director.stopSoundCalls.count == 1)
        effects.frames.stopEndedHitSounds(1.5)
        #expect(director.stopSoundCalls.map(\.source) == [Self.actor, Self.actor])
        #expect(director.forcePlaySoundCalls.isEmpty)
    }

    @Test func onlyAnEffectOnTheActorIsActive() {
        let active = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)
        let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x32)
        host.fakeWorldState.componentResult = ActiveEffectState(effects: [ActiveEffect(
            sequence: 1,
            source: ActiveEffectSource(kind: .spell, record: active),
            effect: active,
            mode: .modifier,
            isDetrimental: true,
            duration: 5,
            values: [ActiveEffectValue(index: 24, magnitude: 10)]
        )])
        #expect(adapter().hasActiveEffect(active, on: Self.actor))
        #expect(!adapter().hasActiveEffect(other, on: Self.actor))
        #expect(host.fakeWorldState.componentCalls == [Self.actor, Self.actor])
    }
}
