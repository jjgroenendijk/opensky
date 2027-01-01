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
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0, values: FixedActorValues(),
            spellPluginName: plugin, baselines: nil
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

    /// A staff shows and sounds its main effect as a spell does, while it is drawn.
    @Test func aDrawnStaffShowsItsEnchantmentInItsHand() throws {
        let coordinator = try coordinator(left: nil)
        let cues = coordinator.castingCues
        cues.advanceCastingCues(weaponsDrawn: false)
        #expect(coordinator.castingState.handArt.isEmpty)
        cues.advanceCastingCues(weaponsDrawn: true)
        let staff = try #require(coordinator.heldStaves.heldStaff(of: .player, in: .right)).spell
        #expect(coordinator.castingState.handArt
            == [CastSlot(caster: .player, hand: .right): staff.key])
        #expect(coordinator.castingState.itemSpells[staff.key]?.key == staff.key)
        cues.advanceCastingCues(weaponsDrawn: false)
        #expect(coordinator.castingState.handArt.isEmpty)
    }

    /// A button held since the staff was away casts after 1.5 seconds, as a spell's does.
    @Test func aHeldPressWithTheStaffAwayCastsAfterAWait() throws {
        let step = try coordinator(left: nil).frameStep
        let intent = CastingIntent(rightHeld: true, deltaTime: 1)
        #expect(!step.holdingSheathedPresses(intent, weaponsDrawn: false).rightHeld)
        #expect(!step.holdingSheathedPresses(intent, weaponsDrawn: true).rightHeld)
        #expect(step.holdingSheathedPresses(intent, weaponsDrawn: true).rightHeld)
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

extension HeldStaffHandTests {
    /// A cast that stops while it charges gives the staff its charge back.
    @Test func aStoppedChargeGivesTheStaffItsChargeBack() throws {
        let equipment = FakeHandEquipment()
        let coordinator = try coordinator(left: nil, equipment: equipment)
        let bridge = coordinator.casterBridge
        let spell = try #require(bridge.staffSpell(in: .right, of: .player))
        bridge.spendStaffCharge(60, of: spell, on: .player)
        bridge.returnStaffCharge(20, of: spell, on: .player)
        #expect(bridge.staffCharge(of: spell, on: .player) == 1460)
        let worn = equipment.worn
        equipment.worn = []
        bridge.returnStaffCharge(20, of: spell, on: .player)
        equipment.worn = worn
        #expect(bridge.staffCharge(of: spell, on: .player) == 1460, "the staff was away")
    }
}
