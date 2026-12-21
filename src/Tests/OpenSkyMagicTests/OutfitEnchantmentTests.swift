// An actor's outfit enchantments start when the actor loads, and an auto-calculated
// enchantment keeps each effect's share of its cost. Records are synthetic.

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
struct OutfitEnchantmentTests {
    private static let guardKey = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)
    private static let ring = FormID(0x0700)
    private static let effect: UInt32 = 0x0052
    private static let enchantment: UInt32 = 0x0043

    private static func plugin() throws -> ESMFile {
        try SpellStoreFixture.plugin(records: [
            ESMFixture.record(
                "MGEF", formID: effect,
                data: ESMFixture.field("EDID", ESMFixture.zstring("TestFortify"))
                    + ESMFixture.field("DATA", ActiveEffectFixture.data(
                        flags: [.recover], archetype: 34, primaryValue: 41
                    ))
            ),
            EnchantmentFixture.record(
                formID: enchantment, editorID: "TestEnchRing", name: "Warding",
                enit: EnchantmentFixture.enit(castingType: 0, delivery: 0),
                effects: [.init(effect, magnitude: 20)]
            ),
            ESMFixture.record(
                "ARMO", formID: ring.rawValue,
                data: ESMFixture.field("EDID", ESMFixture.zstring("TestRing"))
                    + InventoryFixture.formIDField("EITM", enchantment)
                    + ESMFixture.field("DATA", InventoryFixture.valueWeightData(
                        value: 200, weight: 1
                    ))
            )
        ])
    }

    private func session() throws -> (coordinator: MagicCoordinator, world: FakeMagicWorld) {
        let file = try Self.plugin()
        let name = ActiveEffectFixture.pluginName
        let enchantments = EnchantmentStore(plugins: [(name, file)])
        let equipment = FakeHandEquipment()
        equipment.worn = [Self.ring]
        let world = FakeMagicWorld()
        world.equipment = equipment
        world.inventory = FakeInventory(baselines: InventoryBaselineResolver.build(
            from: file,
            enchantments: ItemEnchantmentResolver(store: enchantments, pluginName: name)
        ))
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(name, file)]),
            pluginName: name,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.enchantments = enchantments
        return (MagicCoordinator(world: world, data: data), world)
    }

    @Test func aLoadedActorWearsItsEnchantmentsOnce() throws {
        let (coordinator, world) = try session()
        let holder = ActorValueHolder(
            key: Self.guardKey, subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        func effectCount() -> Int {
            coordinator.withEffects { $0.state(of: holder).effects.count } ?? -1
        }
        world.residents = [Self.guardKey]
        coordinator.weaponEnchantments.advanceEquipSlots(playerWeaponsDrawn: false)
        #expect(effectCount() == 0, "an actor whose values are not found yet waits")
        world.holders[Self.guardKey] = holder
        coordinator.weaponEnchantments.advanceEquipSlots(playerWeaponsDrawn: false)
        #expect(effectCount() == 1)
        coordinator.weaponEnchantments.advanceEquipSlots(playerWeaponsDrawn: false)
        #expect(effectCount() == 1)
        world.residents = []
        coordinator.weaponEnchantments.advanceEquipSlots(playerWeaponsDrawn: false)
        #expect(coordinator.castingState.outfitted.isEmpty)
    }

    @Test func anAutoCalculatedCostKeepsItsShares() throws {
        let (coordinator, _) = try session()
        let profile = try #require(
            coordinator.weaponEnchantments.enchantmentProfile(of: Self.ring)
        )
        #expect(profile.effectCosts.count == 1)
    }
}
