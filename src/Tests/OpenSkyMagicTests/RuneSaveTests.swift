// The waiting runes live in the world state, and a load brings them back
// (docs/skyrim/magic/runes.md#in-a-save).

import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyWorldState
import Testing

@MainActor
struct RuneSaveTests {
    private static let firebolt = SpellbookFixture.key(SpellbookFixture.Spell.firebolt)

    private struct Rig {
        let world: FakeMagicWorld
        let store: WorldStateStore
        let coordinator: MagicCoordinator
    }

    private func rig(store: WorldStateStore = WorldStateStore()) throws -> Rig {
        let world = FakeMagicWorld()
        let index = try SpellbookFixture.index()
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(), store: SpellbookFixture.effectStore(index: index),
            pluginName: SpellbookFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime(store: store).0, values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName, baselines: nil
        )
        return Rig(
            world: world, store: store, coordinator: MagicCoordinator(world: world, data: data)
        )
    }

    /// The rune's age, countdown, power, and hand come back in a new session.
    @Test func aRuneComesBackAsItWas() throws {
        let first = try rig()
        let spell = try #require(first.coordinator.caster?.spellbook.record(Self.firebolt))
        var payload = spell.payload(caster: .player).replacingMagnitude(99)
        payload.hand = .left
        var rune = PlacedRune(
            payload: payload, position: SIMD3(1, 2, 3), body: first.world.rune
        )
        rune.fuse.notice(.generated(7), burning: 5) { true }
        first.coordinator.runeState.runes = [rune]
        first.coordinator.runePlacement.advanceRunes(delta: 1)

        let second = try rig(store: first.store)
        second.coordinator.runePlacement.advanceRunes(delta: 0)
        let back = try #require(second.coordinator.runeState.runes.first)
        #expect(back.payload == payload)
        #expect(back.position == SIMD3(1, 2, 3))
        #expect(back.age == 1)
        #expect(back.fuse.remaining == 4)
        #expect(back.fuse.trigger == .generated(7))
    }

    @Test func aStateWithoutRunesRemovesThem() throws {
        let rig = try rig()
        let spell = try #require(rig.coordinator.caster?.spellbook.record(Self.firebolt))
        rig.coordinator.runeState.runes = [PlacedRune(
            payload: spell.payload(caster: .player), position: .zero, body: rig.world.rune
        )]
        rig.coordinator.runePlacement.advanceRunes(delta: 0.1)
        #expect(rig.coordinator.runeState.runes.count == 1)
        rig.store.set(PlacedRunesState(), for: .player)
        rig.coordinator.runePlacement.advanceRunes(delta: 0.1)
        #expect(rig.coordinator.runeState.runes.isEmpty)
    }

    @Test func aRuneOfAnUnknownSpellIsDropped() throws {
        let rig = try rig()
        let gone = SavedRune(spell: .plugin(name: "gone.esp", objectID: 1), caster: .player)
        rig.store.set(PlacedRunesState(runes: [gone]), for: .player)
        rig.coordinator.runePlacement.advanceRunes(delta: 0.1)
        #expect(rig.coordinator.runeState.runes.isEmpty)
    }
}
