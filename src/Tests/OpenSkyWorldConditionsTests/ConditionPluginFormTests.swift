// A condition names forms with the numbers of its own plugin. An add-on that lists one master
// of two stands at index 01 in its own records and at index 02 in the load order.

import Foundation
import OpenSkyConditions
@testable import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct ConditionPluginFormTests {
    private static let ownForm: UInt32 = 0x0100_0800
    private static let loadOrderForm: UInt32 = 0x0200_0800

    private let effects: MagicEffectStore
    private let spells: SpellStore
    private let enchantments: EnchantmentStore
    private let items: ItemDefinitionStore

    init() throws {
        let entry = InventoryFixture.effectFields(
            effect: 0x50, magnitude: 1, area: 0, duration: 2
        ) + Self.condition
        let name = { (text: String) in ESMFixture.field("EDID", ESMFixture.zstring(text)) }
        let addOn = try ESMFixture.plugin(masters: ["Base.esm"], records: [
            ESMFixture.record(
                "MGEF", formID: 0x0100_0051,
                data: name("Tame") + ESMFixture.field("DATA", MagicEffectFixture.data(baseCost: 1))
                    + Self.condition
            ),
            ESMFixture.record("SPEL", formID: 0x0100_0060, data: name("Shout") + entry),
            ESMFixture.record("ENCH", formID: 0x0100_0070, data: name("Rune") + entry),
            ESMFixture.record(
                "ALCH", formID: 0x0100_0080,
                data: name("Drink")
                    + ESMFixture.field("ENIT", InventoryFixture.enitData(value: 1, flags: 0))
                    + entry
            )
        ])
        let base = try ESMFixture.plugin(records: [SpellStoreFixture.magicEffect(
            formID: 0x50, editorID: "Fire", name: "Fire", cost: 1
        )])
        let other = try ESMFixture.plugin(masters: ["Base.esm"], records: [])
        let plugins = [("Base.esm", base), ("Other.esm", other), ("AddOn.esm", addOn)]
        let index = RecordIndex(plugins: plugins, recordTypes: ["MGEF", "SPEL", "ENCH"])
        effects = MagicEffectStore(index: index)
        spells = SpellStore(index: index, effects: effects)
        enchantments = EnchantmentStore(index: index, effects: effects)
        items = ItemDefinitionStore(loadOrder: LoadOrderPlugins(plugins))
    }

    private static var condition: Data {
        DialogueFixture.condition(functionIndex: 1, comparisonValue: 1, parameter1: ownForm)
    }

    private func id(_ objectID: UInt32) -> ResolvedFormID {
        ResolvedFormID(plugin: "AddOn.esm", objectID: objectID)
    }

    /// Function 1 answers 1 when it gets the form in the load order.
    private func holds(_ list: ConditionList) -> Bool {
        let function = ConditionFunction(index: 1, name: "Form", parameter1: .formID) { call in
            .success(call.condition.parameter1.rawValue == Self.loadOrderForm ? 1 : 0)
        }
        var registry = ConditionFunctionRegistry()
        registry.register(function)
        var evaluator = ConditionEvaluator(context: ConditionContext(functions: registry))
        let holds = evaluator.evaluate(list).isTrue
        #expect(evaluator.context.formIDTranslation == nil, "the list's own space ends with it")
        return holds
    }

    @Test func aMagicEffectAsksAboutTheFormOfItsPlugin() throws {
        #expect(try holds(#require(effects.effect(id(0x51))).effect.conditions))
    }

    @Test func aSpellAsksAboutTheFormOfItsPlugin() throws {
        let entry = try #require(spells.spell(id(0x60))?.effects.first)
        #expect(holds(entry.item.conditions))
    }

    @Test func anEnchantmentAsksAboutTheFormOfItsPlugin() throws {
        let entry = try #require(enchantments.enchantment(id(0x70))?.effects.first)
        #expect(holds(entry.item.conditions))
    }

    @Test func aPotionAsksAboutTheFormOfItsPlugin() throws {
        let entry = try #require(items.ingestibles[0x0200_0080]?.effects.first)
        #expect(holds(entry.conditions))
    }
}
