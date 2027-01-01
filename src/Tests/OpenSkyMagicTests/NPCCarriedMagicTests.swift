// The scrolls, staffs, and potions an NPC carries as things it could use in a fight
// (docs/skyrim/combat/magic-choice.md).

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
import OpenSkyMagicInterface
import Testing

@MainActor
struct NPCCarriedMagicTests {
    private static let scroll = FormID(0x0500)
    private static let staff = FormID(0x0501)
    private static let sword = FormID(0x0502)
    private static let potion = FormID(0x0503)
    private static let staffAnimation: UInt8 = 8
    private static let mage = ActorValueHolder(
        key: .plugin(name: "base.esm", objectID: 0x0910),
        subject: .actor(base: FormID(0x0F02)), cell: nil
    )

    private let equipment = FakeHandEquipment()
    private let coordinator: MagicCoordinator

    init() throws {
        let plugin = SpellbookFixture.pluginName
        let file = try SpellStoreFixture.plugin(
            records: SpellStoreFixture.effectRecords + [
                EnchantmentFixture.record(
                    formID: 0x42, editorID: "TestStaffEnch", name: "Sparks",
                    enit: EnchantmentFixture.enit(cost: 60, amount: 1500, type: 0x0C),
                    effects: [.init(0x50, magnitude: 25)]
                ),
                Self.weapon(Self.staff, animation: Self.staffAnimation, enchantment: 0x42),
                Self.weapon(Self.sword, animation: 1),
                ActiveEffectFixture.ingestible(
                    formID: Self.potion.rawValue, editorID: "TestPotion",
                    effects: [.init(0x50, magnitude: 25)]
                )
            ]
        )
        let enchantments = EnchantmentStore(plugins: [(plugin, file)])
        let inventory = FakeInventory(baselines: InventoryBaselineResolver.build(
            from: file,
            enchantments: ItemEnchantmentResolver(store: enchantments, pluginName: plugin)
        ))
        for item in [Self.scroll, Self.staff, Self.sword, Self.potion] {
            try inventory.add(item, count: 2, to: InventoryHolder(actor: Self.mage))
        }
        let world = FakeMagicWorld()
        world.equipment = equipment
        world.inventory = inventory
        var data = MagicSessionData()
        data.enchantments = enchantments
        data.effects = MagicEffectsData(
            values: FixedActorValues(), store: MagicEffectStore(plugins: [(plugin, file)]),
            pluginName: plugin, conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime(
                equipment: equipment, extraRecords: [Self.scrollRecord()]
            ).0,
            values: FixedActorValues(), spellPluginName: plugin, baselines: nil
        )
        coordinator = MagicCoordinator(world: world, data: data)
    }

    private static func weapon(
        _ item: FormID, animation: UInt8, enchantment: UInt32? = nil
    ) -> Data {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Weapon\(item.rawValue)"))
        if let enchantment {
            fields += InventoryFixture.formIDField("EITM", enchantment)
            fields += ESMFixture.field("EAMT", EnchantmentFixture.chargeField(1500))
        }
        fields += InventoryFixture.formIDField("ETYP", SpellbookFixture.Slot.eitherHand)
        fields += ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 100, weight: 8, damage: 0)
        )
        fields += ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
            animation: animation, speed: 1, reach: 1, flags: 0
        ))
        return ESMFixture.record("WEAP", formID: item.rawValue, data: fields)
    }

    /// A `SCRL` differs from a `SPEL` in its signature only, for what a hand reads.
    private static func scrollRecord() -> Data {
        var record = SpellbookFixture.spell(
            formID: scroll.rawValue, editorID: "TestScroll",
            equipType: SpellbookFixture.Slot.eitherHand,
            spit: SpellbookFixture.spit(type: 0, chargeTime: 0, casting: 1, delivery: 0),
            effects: [SpellbookFixture.EffectSpec(SpellbookFixture.restoreHealth, 5, 0)]
        )
        record.replaceSubrange(record.startIndex ..< record.startIndex + 4, with: Data("SCRL".utf8))
        return record
    }

    private func source(_ origin: NPCMagicOrigin) -> NPCMagicSource? {
        coordinator.npcSources.sources(of: Self.mage, heldOnly: false)
            .first { $0.origin == origin }
    }

    @Test func eachCarriedItemIsOneSourceWithItsCopies() throws {
        let all = coordinator.npcSources.sources(of: Self.mage, heldOnly: false)
        #expect(Set(all.map(\.order)) == Set(
            [Self.scroll, Self.staff, Self.potion].map(\.rawValue)
        ), "a sword casts nothing")
        #expect(all.allSatisfy { $0.copies == 2 })
        let foundScroll = source(.scroll(Self.scroll))
        let scroll = try #require(foundScroll)
        #expect(scroll.hands != nil)
        #expect(scroll.heldIn.isEmpty)
        let foundPotion = source(.potion(Self.potion))
        let potion = try #require(foundPotion)
        #expect(potion.effects.count == 1)
        #expect(potion.hands == nil, "a potion takes no hand")
    }

    @Test func aStaffShowsTheHandItIsIn() throws {
        #expect(source(.staff(Self.staff))?.heldIn.isEmpty == true)
        #expect(coordinator.npcSources.staffCharges(of: Self.mage).isEmpty)
        equipment.worn = [Self.staff]
        let held = try #require(coordinator.npcSources.staff(Self.staff, for: Self.mage))
        #expect(held.heldIn == [.right])
        #expect(coordinator.npcSources.staffCharges(of: Self.mage) == [.right: 1500])
        let inHand = coordinator.npcSources.sources(of: Self.mage, heldOnly: true)
        #expect(inHand.map(\.origin) == [.staff(Self.staff)])
        #expect(coordinator.npcSources.staff(Self.sword, for: Self.mage) == nil)
    }

    /// The conditions of an effect are asked about its receiver.
    @Test func anEffectWithoutConditionsHoldsAndNamesItsItem() throws {
        let effect = try #require(source(.potion(Self.potion))?.effects.first)
        #expect(coordinator.npcSources.holds(effect, on: Self.mage, by: Self.mage.key))
        #expect(coordinator.npcSources.boundWeapon(of: effect) == FormID(0x100))
    }
}
