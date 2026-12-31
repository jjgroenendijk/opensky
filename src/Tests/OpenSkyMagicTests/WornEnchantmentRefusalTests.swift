// A worn enchantment that may run only once keeps a second one off
// (docs/skyrim/ui/inventory-menu.md#a-second-bound-weapon-enchantment). Records are synthetic.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct WornEnchantmentRefusalTests {
    private static let single: UInt32 = 0x52
    private static let plain: UInt32 = 0x53
    private static let uncosted: UInt32 = 0x54
    private static let ring = FormID(0x700)
    private static let gloves = FormID(0x701)
    private static let plainHelmet = FormID(0x702)
    private static let uncostedBoots = FormID(0x703)

    private let world = FakeMagicWorld()
    private let equipment = FakeHandEquipment()
    private let coordinator: MagicCoordinator

    init() throws {
        let flags: [UInt32: MagicEffectFlags] = [
            Self.single: [.recover, .singleInstance], Self.plain: [.recover],
            Self.uncosted: [.recover, .singleInstance, .leftOutOfCost]
        ]
        let effects = flags.sorted { $0.key < $1.key }.map { id, flags in
            ActiveEffectFixture.magicEffect(
                formID: id, editorID: "Effect\(id)", name: "Effect",
                data: ActiveEffectFixture.data(flags: flags, archetype: 34, primaryValue: 41)
            )
        }
        let pieces = [
            (Self.ring, Self.single), (Self.gloves, Self.single), (Self.plainHelmet, Self.plain),
            (Self.uncostedBoots, Self.uncosted)
        ]
        let armour = pieces.flatMap { piece, effect in
            let enchantment = piece.rawValue + 0x100
            return [
                EnchantmentFixture.record(
                    formID: enchantment, editorID: "Ench\(enchantment)", name: "Bound",
                    enit: EnchantmentFixture.enit(castingType: 0, delivery: 0),
                    effects: [.init(effect, magnitude: 20)]
                ),
                ESMFixture.record(
                    "ARMO", formID: piece.rawValue,
                    data: ESMFixture.field("EDID", ESMFixture.zstring("Armour\(enchantment)"))
                        + InventoryFixture.formIDField("EITM", enchantment)
                        + ESMFixture.field("DATA", InventoryFixture.valueWeightData(
                            value: 200, weight: 1
                        ))
                )
            ]
        }
        let file = try SpellStoreFixture.plugin(records: effects + armour)
        let name = ActiveEffectFixture.pluginName
        let enchantments = EnchantmentStore(plugins: [(name, file)])
        world.equipment = equipment
        world.inventory = FakeInventory(baselines: InventoryBaselineResolver.build(
            from: file,
            enchantments: ItemEnchantmentResolver(store: enchantments, pluginName: name)
        ))
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(), store: MagicEffectStore(plugins: [(name, file)]),
            pluginName: name, conditionRegistry: ConditionFunctionRegistry()
        )
        data.enchantments = enchantments
        coordinator = MagicCoordinator(world: world, data: data)
    }

    private func refuses(_ item: FormID) -> Bool {
        coordinator.weaponEnchantments.refusesWornEnchantment(of: item, on: .player)
    }

    private func wear(_ items: [FormID]) {
        equipment.worn = items
        coordinator.weaponEnchantments.equipmentChanged(on: .player)
    }

    @Test func aSecondSingleEffectIsRefusedWhileAnotherItemRunsOne() {
        #expect(!refuses(Self.gloves), "nothing is worn")
        wear([Self.ring])
        #expect(refuses(Self.gloves))
        #expect(!refuses(Self.ring), "it is already on")
        #expect(!refuses(Self.plainHelmet))
        #expect(!refuses(Self.uncostedBoots), "the flag 0x01000000 frees it")
        #expect(!refuses(FormID(0x7FF)), "no such armour")
        wear([])
        #expect(!refuses(Self.gloves))
    }

    @Test func otherWornEnchantmentsDoNotCount() {
        wear([Self.plainHelmet, Self.uncostedBoots])
        #expect(!refuses(Self.gloves))
    }
}
