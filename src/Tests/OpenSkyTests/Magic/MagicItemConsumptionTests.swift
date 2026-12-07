// Consuming a potion and eating an ingredient:
// the inventory half of the first consumer.
//
// Records are synthetic and built in code (`ActiveEffectFixture`) — never
// extracted game files (AGENTS.md "Legal & IP boundary"). The ingredient rule
// is UESP "Skyrim:Alchemy Effects", cited at `ItemDefinitionStore.magicItemUse`.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct MagicItemConsumptionTests {
    private let potion = FormID(0x0000_0700)
    private let ingredient = FormID(0x0000_0701)
    private let sword = FormID(0x0000_0702)

    private struct Harness {
        let effects: ActiveEffectRuntime
        let inventory: InventoryRuntime
    }

    private func harness() throws -> Harness {
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + [
                ActiveEffectFixture.ingestible(
                    formID: potion.rawValue,
                    editorID: "TestHealingPotion",
                    effects: [
                        ActiveEffectFixture.EffectSpec(
                            ActiveEffectFixture.restoreHealth, magnitude: 25
                        )
                    ]
                ),
                ActiveEffectFixture.ingredient(
                    formID: ingredient.rawValue,
                    editorID: "TestIngredient",
                    effects: [
                        ActiveEffectFixture.EffectSpec(
                            ActiveEffectFixture.restoreHealth, magnitude: 5
                        ),
                        ActiveEffectFixture.EffectSpec(
                            ActiveEffectFixture.damageHealth, magnitude: 40
                        )
                    ]
                ),
                ESMFixture.record(
                    "WEAP",
                    formID: sword.rawValue,
                    data: ESMFixture.field("EDID", ESMFixture.zstring("TestSword"))
                        + ESMFixture.field(
                            "DATA",
                            InventoryFixture.weaponData(value: 10, weight: 9, damage: 8)
                        )
                )
            ]
        )
        let store = WorldStateStore()
        let baselines = InventoryBaselineResolver.build(from: file)
        let values = ActorValueRuntime(
            store: store,
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(repeating: 100),
                    regenPercentPerSecond: .zero
                )
            )
        )
        return Harness(
            effects: ActiveEffectRuntime(
                values: values,
                effects: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
                conditions: ConditionContext(functions: .magicTests)
            ),
            inventory: InventoryRuntime(store: store, baselines: baselines)
        )
    }

    /// The milestone's headline path: the player carries a healing potion,
    /// drinks it, loses the unit and gains the health.
    @Test func drinkingAHealingPotionRemovesOneUnitAndRestoresHealth() throws {
        let harness = try harness()
        var effects = harness.effects
        try harness.inventory.add(potion, count: 2, to: .player)
        effects.values.damage(.health, by: 40, on: .player)

        let outcome = try MagicItemConsumption.consume(
            potion, into: &effects,
            use: (.player, .player),
            from: (inventory: harness.inventory, plugin: ActiveEffectFixture.pluginName)
        )
        #expect(outcome.kind == .potion)
        #expect(outcome.entryCount == 1)
        #expect(outcome.stored.isEmpty)
        #expect(harness.inventory.count(of: potion, in: .player) == 1)
        #expect(effects.values.current(of: .player).health == 85)
    }

    /// "Eating a sample of that ingredient will provide a small version of that
    /// effect" — the first effect only, so the second one never lands.
    @Test func eatingAnIngredientAppliesOnlyItsFirstEffect() throws {
        let harness = try harness()
        var effects = harness.effects
        try harness.inventory.add(ingredient, count: 1, to: .player)
        effects.values.damage(.health, by: 20, on: .player)

        let outcome = try MagicItemConsumption.consume(
            ingredient, into: &effects,
            use: (.player, .player),
            from: (inventory: harness.inventory, plugin: ActiveEffectFixture.pluginName)
        )
        #expect(outcome.kind == .ingredient)
        #expect(outcome.entryCount == 1)
        // The 40-point damage-health effect is the ingredient's second and is
        // not applied by eating it.
        #expect(effects.values.current(of: .player).health == 85)
        #expect(harness.inventory.count(of: ingredient, in: .player) == 0)
    }

    /// Something that is not an ALCH or an INGR is refused and costs nothing.
    @Test func consumingSomethingInedibleIsRefused() throws {
        let harness = try harness()
        var effects = harness.effects
        try harness.inventory.add(sword, count: 1, to: .player)
        #expect(throws: MagicItemConsumeError.notConsumable(sword)) {
            try MagicItemConsumption.consume(
                sword, into: &effects,
                use: (.player, .player),
                from: (inventory: harness.inventory, plugin: ActiveEffectFixture.pluginName)
            )
        }
        #expect(harness.inventory.count(of: sword, in: .player) == 1)
    }

    /// A potion the player does not carry applies nothing.
    @Test func consumingWhatIsNotCarriedIsRefused() throws {
        let harness = try harness()
        var effects = harness.effects
        #expect(throws: MagicItemConsumeError.noneCarried(potion)) {
            try MagicItemConsumption.consume(
                potion, into: &effects,
                use: (.player, .player),
                from: (inventory: harness.inventory, plugin: ActiveEffectFixture.pluginName)
            )
        }
        #expect(effects.values.current(of: .player).health == 100)
    }

    /// A potion from a later plugin names that plugin as its effects' source,
    /// even when its effects resolve against the master.
    @Test func aPotionFromALaterPluginNamesThatPlugin() throws {
        let laterPotion = FormID(0x0100_0700)
        let later = try ActiveEffectFixture.plugin(records: [
            ActiveEffectFixture.ingestible(
                formID: 0x700,
                editorID: "TestLaterPotion",
                effects: [ActiveEffectFixture.EffectSpec(
                    ActiveEffectFixture.fortifyHealth, magnitude: 10, duration: 30
                )]
            )
        ])
        let master = try ActiveEffectFixture.plugin(records: ActiveEffectFixture.effectRecords)
        let store = WorldStateStore()
        var effects = ActiveEffectRuntime(
            values: ActorValueRuntime(store: store, baselines: ActorValueBaselineFixture.flat()),
            effects: MagicEffectStore(plugins: [
                (ActiveEffectFixture.pluginName, master), ("Later.esp", later)
            ]),
            conditions: ConditionContext(functions: .magicTests)
        )
        let inventory = InventoryRuntime(
            store: store,
            baselines: InventoryBaselineResolver.build(from: LoadOrderPlugins([
                (ActiveEffectFixture.pluginName, master), ("Later.esp", later)
            ]))
        )
        try inventory.add(laterPotion, count: 1, to: .player)

        let outcome = try MagicItemConsumption.consume(
            laterPotion, into: &effects,
            use: (.player, .player),
            from: (inventory: inventory, plugin: ActiveEffectFixture.pluginName)
        )
        #expect(outcome.stored.map(\.source.record) == [
            .plugin(name: "later.esp", objectID: 0x700)
        ])
    }
}
