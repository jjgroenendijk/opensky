// Which hand holds a staff: the left hand's item is the left staff, and every other worn
// staff is the right hand's. The plugin's one WEAP carries a staff enchantment.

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
struct HeldStaffHandTests {
    private static let staff = FormID(0x0500)

    private func coordinator(
        left: LeftHandHold?, equipment: FakeHandEquipment = FakeHandEquipment()
    ) throws -> MagicCoordinator {
        let enchantment = EnchantmentFixture.record(
            formID: 0x42, editorID: "TestStaffEnch", name: "Sparks",
            enit: EnchantmentFixture.enit(
                cost: 60, amount: 1500, type: 0x0C
            ),
            effects: [.init(0x50, magnitude: 25)]
        )
        let weapon = ESMFixture.record(
            "WEAP", formID: Self.staff.rawValue,
            data: ESMFixture.field("EDID", ESMFixture.zstring("TestStaff"))
                + InventoryFixture.formIDField("EITM", 0x42)
                + ESMFixture.field("EAMT", EnchantmentFixture.chargeField(1500))
                + ESMFixture.field("DATA", InventoryFixture.weaponData(
                    value: 100, weight: 8, damage: 0
                ))
        )
        let file = try SpellStoreFixture.plugin(
            records: SpellStoreFixture.effectRecords + [enchantment, weapon]
        )
        let plugin = ActiveEffectFixture.pluginName
        let enchantments = EnchantmentStore(plugins: [(plugin, file)])
        equipment.worn = [Self.staff]
        equipment.left = left
        let world = FakeMagicWorld()
        world.equipment = equipment
        world.inventory = FakeInventory(baselines: InventoryBaselineResolver.build(
            from: file,
            enchantments: ItemEnchantmentResolver(store: enchantments, pluginName: plugin)
        ))
        var data = MagicSessionData()
        data.enchantments = enchantments
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(plugin, file)]),
            pluginName: plugin,
            conditionRegistry: ConditionFunctionRegistry()
        )
        return MagicCoordinator(world: world, data: data)
    }

    private func hands(left: LeftHandHold?) throws -> [Bool] {
        let staves = try coordinator(left: left).heldStaves
        return [
            staves.heldStaff(of: .player, in: .left) != nil,
            staves.heldStaff(of: .player, in: .right) != nil
        ]
    }

    @Test func eachHandAnswersForItsOwnStaff() throws {
        #expect(try hands(left: nil) == [false, true])
        #expect(try hands(left: LeftHandHold(item: Self.staff)) == [true, false])
        #expect(try hands(left: LeftHandHold(item: Self.staff, paired: true)) == [true, true])
    }

    /// The staff's own charge pays, and a spell of a staff no longer held has none.
    @Test func aStaffCastSpendsTheStaffsCharge() throws {
        let equipment = FakeHandEquipment()
        let coordinator = try coordinator(left: nil, equipment: equipment)
        let spell = try #require(coordinator.casterBridge.staffSpell(in: .right, of: .player))
        #expect(coordinator.casterBridge.staffCharge(of: spell, on: .player) == 1500)
        coordinator.casterBridge.spendStaffCharge(60, of: spell, on: .player)
        #expect(coordinator.casterBridge.staffCharge(of: spell, on: .player) == 1440)
        equipment.worn = []
        #expect(coordinator.casterBridge.staffCharge(of: spell, on: .player) == 0)
    }
}
