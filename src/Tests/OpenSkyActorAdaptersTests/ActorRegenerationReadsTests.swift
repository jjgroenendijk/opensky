// What the regeneration of an actor reads from the session
// (docs/skyrim/progression/actor-value-store.md#regeneration).

@testable import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct ActorRegenerationReadsTests {
    private static let actor = ReferenceKey.generated(3)
    private let host = ActorHost()

    private func effect(
        _ kind: ActiveEffectSourceKind, _ mode: ActiveEffectMode, on value: ActorValueKind
    ) -> ActiveEffect {
        ActiveEffect(
            sequence: 1, source: ActiveEffectSource(kind: kind, record: .generated(8)),
            effect: .generated(9), mode: mode, isDetrimental: false, duration: 60,
            values: [ActiveEffectValue(
                index: ActorValueIdentity.index(of: value), magnitude: 20, applied: 20
            )]
        )
    }

    @Test func onlySpellsAndTimedEnchantmentsAreLeftOutOfThePlayersMaximum() {
        let actors = ActorWorldAdapter(game: host)
        #expect(actors.playerSpellModifier(of: .magicka) == 0)
        let effects = FakeActiveEffectRuntimePort()
        host.fakeMagic.effects = effects
        effects.activeResult = [
            effect(.spell, .modifier, on: .magicka), effect(.potion, .modifier, on: .magicka),
            effect(.enchantment, .constant, on: .magicka), effect(
                .ability,
                .constant,
                on: .magicka
            ),
            effect(.enchantment, .modifier, on: .magicka), effect(.spell, .modifier, on: .health)
        ]
        #expect(actors.playerSpellModifier(of: .magicka) == 40)
        #expect(actors.playerSpellModifier(of: .health) == 20)
    }

    @Test func theScriptStateSaysWhoKneelsAndWhoCannotDie() {
        let actors = ActorWorldAdapter(game: host)
        #expect(!actors.isUnkillable(Self.actor))
        let bridge = FakePapyrusWorldStateBridgePort()
        var state = ScriptedReferenceState()
        bridge.scriptedStateResult = state
        bridge.actorFlagsResult = [.protected]
        host.fakeScripts.bridge = bridge
        #expect(actors.isUnkillable(Self.actor))
        #expect(!actors.isBleedingOut(Self.actor))
        state.setFlag(ScriptedStateName.bleedingOut, true)
        bridge.scriptedStateResult = state
        #expect(actors.isBleedingOut(Self.actor))
        bridge.actorFlagsResult = []
        #expect(!actors.isUnkillable(Self.actor))
    }

    @Test func aPerkChangesOnlyAGain() {
        let actors = ActorWorldAdapter(game: host)
        host.fakePerks.modifiedValueAtOnGivenResult = 9
        #expect(actors.recoveredHealth(6, of: Self.actor) == 9)
        #expect(actors.recoveredHealth(0, of: Self.actor) == 0)
        #expect(host.fakePerks.modifiedValueAtOnGivenCalls
            .map(\.entryPoint) == [.modRecoveredHealth])
    }
}
