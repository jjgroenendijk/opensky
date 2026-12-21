// The magic menu's spell card text: effect descriptions with their numbers filled in,
// and only the entries whose conditions hold for the player.

import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import OpenSkyMagicInterface
import Testing

@MainActor
struct MagicMenuSpellCardTests {
    private static func wired(
        effects: Bool, world: FakeMagicWorld = FakeMagicWorld()
    ) throws -> MagicCoordinator {
        var data = MagicSessionData()
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0,
            values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName,
            baselines: nil
        )
        if effects {
            data.effects = try MagicEffectsData(
                values: FixedActorValues(),
                store: SpellbookFixture.effectStore(index: SpellbookFixture.index()),
                pluginName: SpellbookFixture.pluginName,
                conditionRegistry: ConditionFunctionRegistry()
            )
        }
        return MagicCoordinator(world: world, data: data)
    }

    private static func marked(_ text: String) -> String {
        MagicDescriptionText.highlighted(text)
    }

    private static func cards(_ coordinator: MagicCoordinator) throws -> [String: String] {
        let caster = try #require(coordinator.caster)
        caster.spellbook.grant(
            [SpellbookFixture.Spell.healing, SpellbookFixture.Spell.wardedHeal]
                .map(SpellbookFixture.key),
            to: .player
        )
        return Dictionary(uniqueKeysWithValues: coordinator.magicMenu.magicMenuSpells.map {
            ($0.name, $0.card?.effects ?? "")
        })
    }

    private static func heals(_ points: String, over seconds: String) -> String {
        "Heals \(marked(points)) points over \(marked(seconds)) s. \(marked("Restoration"))"
    }

    @Test func anEffectShowsItsDescriptionWithTheNumbersFilledIn() throws {
        let cards = try Self.cards(Self.wired(effects: true))
        #expect(cards["Healing"] == Self.heals("10", over: "1"))
    }

    @Test func anEntryWhoseConditionsFailIsLeftOut() throws {
        let cards = try Self.cards(Self.wired(effects: true))
        #expect(cards["WardedHeal"] == Self.heals("15", over: "3"))
    }

    @Test func withoutAnEffectRuntimeEveryEntryShows() throws {
        let cards = try Self.cards(Self.wired(effects: false))
        #expect(
            cards["WardedHeal"]
                == Self.heals("15", over: "3") + " FortifyResistFire " + Self.marked("25")
        )
    }
}
