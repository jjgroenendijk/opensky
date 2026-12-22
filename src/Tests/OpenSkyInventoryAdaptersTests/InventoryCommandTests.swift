// The Papyrus part forwards each script call to the inventory and runs the commands it returns.

import OpenSkyFormatsESM
import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct InventoryCommandTests {
    private let host = InventoryHost()
    private var adapter: InventoryWorldAdapter {
        InventoryWorldAdapter(game: host)
    }

    private static let item = FormID(0x30)
    private static let actor = InventoryAdapterFixture.key
    private static let done = InventoryResult(true, commands: [.showNotice("Done")])

    @Test func eachCommandReachesItsSystem() {
        let target = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.open))
        let holder = InventoryHolder(key: Self.actor, owner: .actor(base: FormID(0x20)))
        host.fakeStreamer.interactionTarget = target
        host.fakeMagic.weaponEnchantments.equipmentChangedResult = WornEnchantmentReport.none
        host.fakeInventory.craftingBench.labelledResult = InventoryAdapterFixture.interaction(.take)
        adapter.run([.equipmentChanged(holder), .refreshInteractionTarget, .showNotice("Locked")])
        #expect(host.fakeMagic.weaponEnchantments.equipmentChangedCalls == [holder])
        #expect(host.fakeInventory.craftingBench.labelledCalls == [target.interaction])
        #expect(host.fakeHUD.updateTargetCalls.first??.interaction.action == .take)
        #expect(host.fakeHUD.showNotificationCalls == ["Locked"])
    }

    @Test func noTargetRefreshesToNoTarget() {
        adapter.commands.run([.refreshInteractionTarget])
        #expect(host.fakeHUD.updateTargetCalls.count == 1)
        #expect(host.fakeInventory.craftingBench.labelledCalls.isEmpty)
    }

    @Test func aResultHandsBackItsValueAfterItsCommands() {
        #expect(adapter.run(Self.done))
        #expect(host.fakeHUD.showNotificationCalls == ["Done"])
    }

    @Test func scriptChangesRunTheirCommands() {
        let inventory = host.fakeInventory
        let moved = [InventoryStack(item: Self.item, count: 2)]
        inventory.scriptItems.scriptRemoveResult = InventoryResult(
            moved, commands: [.showNotice("Done")]
        )
        inventory.scriptItems.scriptUnequipSlotResult = Self.done
        inventory.scriptItems.scriptDropObjectResult = InventoryResult(
            Self.actor,
            commands: [.showNotice("Done")]
        )
        inventory.scriptItems.scriptRemoveAllItemsResult = Self.done
        inventory.scriptItems.scriptEquipItemResult = Self.done
        inventory.scriptItems.scriptUnequipItemResult = Self.done
        inventory.scriptItems.scriptSetOutfitResult = Self.done
        inventory.scriptItems.scriptUnequipAllResult = Self.done
        #expect(adapter.removeItem(
            .form(Self.item), count: 2, from: .player, to: Self.actor
        ) == moved)
        #expect(adapter.unequipSlot(32, on: Self.actor))
        #expect(adapter.dropItem(Self.item, count: 1, from: .player) == Self.actor)
        #expect(adapter.removeAllItems(
            from: Self.actor, to: .player, keepOwnership: true, removeQuestItems: false
        ))
        #expect(inventory.scriptItems.scriptRemoveAllItemsCalls.first?.keepOwnership == true)
        #expect(adapter.equipItem(Self.item, on: Self.actor, preventRemoval: false))
        #expect(adapter.unequipItem(Self.item, on: Self.actor))
        #expect(adapter.setOutfit(Self.item, on: Self.actor))
        #expect(adapter.unequipAll(on: Self.actor))
        #expect(host.fakeHUD.showNotificationCalls.count == 8)
        #expect(inventory.scriptItems.scriptRemoveCalls.map(\.other) == [Self.actor])
        #expect(inventory.scriptItems.scriptUnequipSlotCalls.map(\.slot) == [32])
        inventory.scriptItems.scriptSetSleepOutfitResult = Self.done
        #expect(adapter.setSleepOutfit(Self.item, on: Self.actor))
        #expect(inventory.scriptItems.scriptSetSleepOutfitCalls.map(\.key) == [Self.actor])
    }

    @Test func scriptQuestionsReadTheInventory() {
        let inventory = host.fakeInventory
        let added = [InventoryStack(item: Self.item, count: 3)]
        inventory.scriptItems.scriptAddResult = added
        inventory.scriptItems.scriptItemCountResult = 3
        inventory.scriptItems.scriptIsEquippedResult = true
        inventory.scriptItems.scriptEquippedWeaponResult = .some(Self.item)
        inventory.scriptItems.scriptEquippedShieldResult = .some(nil)
        inventory.scriptItems.scriptGoldValueResult = 25
        inventory.scriptItems.scriptApparatusQualityResult = 3
        inventory.scriptItems.scriptSetApparatusQualityResult = true
        inventory.alchemyLab.learnIngredientEffectsResult = true
        inventory.alchemyLab.learnNextIngredientEffectResult = 2
        inventory.alchemyLab.isHostileItemResult = false
        inventory.scriptItems.scriptDressAfterAddResult = Self.done
        #expect(adapter.addItem(.form(Self.item), count: 3, to: .player) == added)
        #expect(inventory.scriptItems.scriptAddCalls.map(\.source) == [.form(Self.item)])
        #expect(inventory.scriptItems.scriptDressAfterAddCalls == [.player])
        #expect(adapter.baselineInventory(of: Self.actor) == nil)
        #expect(adapter.itemCount(Self.item, in: .player) == 3)
        #expect(adapter.isEquipped(Self.item, on: Self.actor) == true)
        #expect(adapter.equippedWeapon(on: Self.actor, leftHand: true) == .some(Self.item))
        #expect(adapter.equippedShield(on: Self.actor) == .some(nil))
        #expect(adapter.goldValue(of: Self.item) == 25)
        #expect(adapter.apparatusQuality(of: Self.item) == 3)
        #expect(adapter.setApparatusQuality(4, of: Self.item))
        #expect(adapter.learnIngredientEffects(Self.item, indices: [0]))
        #expect(adapter.learnNextIngredientEffect(Self.item) == 2)
        #expect(adapter.isHostileItem(Self.item) == false)
        #expect(inventory.scriptItems.scriptBaselineInventoryCalls == [Self.actor])
        #expect(inventory.scriptItems.scriptEquippedWeaponCalls.map(\.leftHand) == [true])
        #expect(inventory.alchemyLab.learnIngredientEffectsCalls.map(\.indices) == [[0]])
    }
}
