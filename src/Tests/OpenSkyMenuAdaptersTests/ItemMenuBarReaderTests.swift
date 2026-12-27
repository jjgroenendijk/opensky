// The bar under an item menu reads the player's gear, purse, and actor values.

import OpenSkyActorsInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct ItemMenuBarReaderTests {
    private let host = MenuHost()

    private func survival(_ value: Float) throws -> GlobalResolution {
        try GlobalResolution(defaults: GlobalFixture.store(GlobalFixture.record(
            formID: 0x20, editorID: "Survival_ModeToggle", type: .float, value: value
        )))
    }

    private func carry() throws {
        let boots = ESMFixture.record("ARMO", formID: 0x30, data: ESMFixture.field(
            "BOD2", ESMFixture.words([1 << 7, 1])
        ) + ESMFixture.field(
            "DATA", InventoryFixture.valueWeightData(value: 25, weight: 5)
        ) + ESMFixture.field("DNAM", ESMFixture.words([500])))
        let inventory = FakeInventoryRuntimePort()
        inventory.baselinesValue = try InventoryBaselineResolver.build(
            from: ESMFixture.plugin(records: [boots])
        )
        inventory.goldFormIDValue = ItemDefinitionStore.vanillaGoldFormID
        inventory.inventoryResult = ReferenceInventoryState(stacks: [
            InventoryStack(item: FormID(0x30), count: 1),
            InventoryStack(item: ItemDefinitionStore.vanillaGoldFormID, count: 137)
        ], equipped: [FormID(0x30)])
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory = inventory
        host.fakeInventory.runtime = runtime
        let cards = FakeInventoryItemCardsPort()
        var card = InventoryItemCard(
            layout: .armour, name: "Boots", kind: "", value: 25, weight: 5, armourRating: 5
        )
        card.warmth = 25
        cards.itemCardResult = card
        host.fakeInventory.itemCards = cards
        host.fakeCombat.shownArmourRatingResult = 7
        host.fakeCombat.shownArmourBonus = 40
    }

    @Test func theBarReadsTheWornGearAndThePurse() throws {
        try carry()
        host.fakeRuntimeState.globalResolutionResult = try survival(0)
        let bar = MenuScreensWorldAdapter(game: host).itemMenuBar
        #expect(bar.gold == 137)
        #expect(bar.armour == 47)
        #expect(bar.warmth == nil)

        host.fakeRuntimeState.globalResolutionResult = try survival(1)
        #expect(MenuScreensWorldAdapter(game: host).itemMenuBar.warmth == 25)
    }

    @Test func theBarReadsTheActorValues() {
        let values = FakeActorValueRuntimePort()
        values.currentResult = ActorValues(health: 80, magicka: 90, stamina: 100)
        values.maximumsResult = ActorValues(health: 120, magicka: 90, stamina: 100)
        values.baseValueResult = 100
        values.valueResult = 2
        values.entryResult = ActorValueEntry(base: 5)
        host.fakeActorValues.runtime = values
        host.fakePerks.modifiedValueAtOnGivenResult = 350
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<WorldNoticeText>.vanilla

        let bar = MenuScreensWorldAdapter(game: host).itemMenuBar

        #expect(bar.meters[.health] == .init(current: 80, full: 120, base: 100))
        #expect(bar.capacity == 350)
        #expect(bar.voicePoints == 2)
        #expect(bar.fullVoicePoints == 5)
        #expect(bar.dragonSouls == "2 Dragon Souls")
    }
}
