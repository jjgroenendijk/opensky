// The menu screens reach the crafting desk, the enchanter, and the shout list through
// their ports.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
@testable import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import Testing

@MainActor
struct CraftingDeskWitnessTests {
    private let host = MenuHost()

    @Test func theTweenMenuReadsTheLevelAndSendsTheCameraOffset() {
        host.fakeProgression.skillsMenuPlayer = .empty
        let session = FakeGameSessionPort()
        host.gameSession = session
        let screens = MenuScreensWorldAdapter(game: host)
        #expect(screens.tweenLevel.level == 1)
        #expect(!screens.tweenLevel.levelUpReady, "no level waits without leveling")
        screens.setMenuViewOffset(MenuViewOffset(fieldOfViewDegrees: 10))
        #expect(session.menuViewOffsetValue?.fieldOfViewDegrees == 10)
    }

    @Test func aBookNeedsTheItemStoreAndAReadNeedsTheScripts() {
        let screens = MenuScreensWorldAdapter(game: host)
        #expect(screens.bookContent(FormID(0x100)) == nil)
        screens.noteBookRead(FormID(0x100), reference: FormID(0x200))
        screens.noteBookRead(FormID(0x100), reference: nil)
    }

    @Test func theCraftingDeskReadsTheOpenStationAndItsTexts() {
        let screens = MenuScreensWorldAdapter(game: host)
        let readout = host.fakeInventory.craftingReadout
        var snapshot = CraftingControlSnapshot(stationName: "Forge", recipes: [])
        snapshot.station = CraftingStationInfo(keywords: [], skill: nil)
        readout.craftingSnapshotValue = snapshot
        #expect(screens.craftingStation != nil)
        #expect(screens.enchanter.enchanterChoices == nil)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<CraftingButtonText>.vanilla
        #expect(screens.craftingButtonTexts == .vanilla)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<CraftingTabText>.vanilla
        #expect(screens.craftingTabTexts == .vanilla)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<EnchantingMenuText>.vanilla
        #expect(screens.enchanter.enchantingTexts == .vanilla)
    }

    @Test func theCraftingDeskReadsTheSkillBarTheCardAndTheComponents() {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeInventory.craftingReadout.craftingSnapshotValue =
            CraftingControlSnapshot(stationName: nil, recipes: [])
        #expect(screens.craftingSkill == nil, "no station is open")
        var recipe = CraftingRecipeReadout(
            id: ResolvedFormID(plugin: "base.esm", objectID: 1), name: "Iron Dagger",
            isEligible: true
        )
        recipe.created = FormID(0x1397E)
        recipe.requirements = [CraftingLineEntry(component: "Iron Ingot", needed: 1, owned: 3)]
        var snapshot = CraftingControlSnapshot(stationName: "Forge", recipes: [recipe])
        snapshot.station = CraftingStationInfo(keywords: [], skill: 10)
        snapshot.description = "Create"
        host.fakeInventory.craftingReadout.craftingSnapshotValue = snapshot
        host.fakeProgression.skillsMenuSkills = [SkillsMenuSkill(
            index: 10, name: "Smithing", description: "", level: 15, progress: 0.5,
            legendaryCount: 0, canMakeLegendary: false
        )]
        #expect(screens.craftingDescription == "Create")
        #expect(screens.craftingSkill == CraftingSkillBar(
            name: "Smithing", level: 15, progress: 0.5
        ))
        #expect(screens.craftingItemCard(FormID(0x1397E)) == nil)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<CraftingCategoryText>.vanilla
        let row = screens.craftingRecipes.first
        #expect(row?.created == FormID(0x1397E))
        #expect(row?.requirements.map(\.text) == ["Iron Ingot (3)"])
    }

    @Test func theCraftingLineAndTheLabsPotionReachTheirPorts() {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<CraftingLineText>.vanilla
        #expect(screens.craftingLineTexts[.requires] == "Requires")
        #expect(screens.craftingLineTexts[.optional] == "Optional")
        let lab = FakeInventoryAlchemyLabPort()
        host.fakeInventory.alchemyLab = lab
        #expect(screens.potionCard == nil)
        lab.potionCard = InventoryItemCard(
            layout: .potion, name: "Potion of Healing", kind: "Potion", value: 20, weight: 0.5
        )
        #expect(screens.potionCard?.name == "Potion of Healing")
        lab.potionModelItem = FormID(0x5661F)
        #expect(screens.potionModelItem == FormID(0x5661F))
    }

    /// The enchantment goes on a plain copy, so the card shows that copy's name and value.
    @Test func thePlainCardShowsTheCopyWithoutAnEnchantment() {
        let screens = MenuScreensWorldAdapter(game: host)
        let cards = FakeInventoryItemCardsPort()
        cards.itemCardResult = InventoryItemCard(
            layout: .weapon, name: "Iron Sword", kind: "Weapon", value: 25, weight: 9
        )
        cards.shownNameResult = "Iron Sword (Fine)"
        host.fakeInventory.itemCards = cards
        #expect(screens.enchanter.plainItemCard(FormID(2)) == nil, "no inventory")
        let inventory = FakeInventoryRuntimePort()
        inventory.copiesResult = [ItemCopy.plain]
        inventory.valueResult = 40
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory = inventory
        runtime.playerValue = .player
        host.fakeInventory.runtime = runtime
        let card = screens.enchanter.plainItemCard(FormID(2))
        #expect(card?.name == "Iron Sword (Fine)")
        #expect(card?.value == 40)
        inventory.copiesResult = []
        #expect(screens.enchanter.plainItemCard(FormID(2)) == nil)
    }

    @Test func theEnchanterCallsReachTheMagicPort() {
        let screens = MenuScreensWorldAdapter(game: host)
        let enchanter = host.fakeMagic.enchanter
        let answer = EnchanterAnswer(text: "Learned", done: true)
        enchanter.disenchantResult = answer
        enchanter.enchantResult = answer
        enchanter.refusalResult = "Choose"
        #expect(screens.enchanter.disenchant(FormID(1)) == answer)
        #expect(screens.enchanter.enchant(EnchanterSelection()) == answer)
        #expect(screens.enchanter.enchantRefusal(EnchanterSelection()) == "Choose")
        var preview = EnchanterPreview()
        preview.uses = 96
        enchanter.previewResult = preview
        #expect(screens.enchanter.preview(of: EnchanterSelection()) == preview)
        let slider = EnchanterSlider(maximum: 30, step: 1, value: 30)
        enchanter.sliderResult = slider
        #expect(screens.enchanter.enchantingSlider(EnchanterSelection()) == slider)
        let readout = host.fakeInventory.craftingReadout
        var snapshot = CraftingControlSnapshot(stationName: "Enchanter", recipes: [])
        var station = CraftingStationInfo(keywords: [], skill: nil)
        station.enchants = true
        snapshot.station = station
        readout.craftingSnapshotValue = snapshot
        enchanter.enchanterChoicesValue = EnchanterChoices()
        #expect(screens.enchanter.enchanterChoices == EnchanterChoices())
    }

    @Test func questionsAndNoticesGoToTheMessageBox() {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<MessageBoxText>.vanilla
        screens.confirm("Destroy it?") { _ in }
        screens.inform("Learned")
        #expect(host.fakeMessages.presentChoicesCalls.map(\.text) == ["Destroy it?", "Learned"])
    }

    @Test func shoutRowsReachTheShoutList() {
        let screens = MenuScreensWorldAdapter(game: host)
        let menu = host.fakeMagic.magicMenu
        menu.unlockShoutResult = ShoutUnlockReply(text: "Unlocked")
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<ShoutMenuText>.vanilla
        #expect(screens.shoutUnlockStep(at: 0) == nil)
        #expect(screens.shoutUnlockStep(at: MenuScreensGiftListsAdapter.shoutTagBase) == nil)
        #expect(screens.unlockShout(at: MenuScreensGiftListsAdapter.shoutTagBase)
            .text == "Unlocked")
        #expect(screens.giftRefusal(FormID(1), actor: .player, giving: false) == nil)
        let gem = ItemListRow(tag: 1, name: "Gem")
        #expect(screens.give(gem, actor: .player, giving: true)
            == GiftMove(text: "No inventory", moved: false))
        screens.answerGiftMenu(token: 1, total: 5)
    }

    /// The rows of the shouts follow the rows of the spells.
    @Test func aReadiedRowIsASpellOrAShout() {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeMagic.menuLines.useKnownSpellLineResult = "Flames"
        #expect(screens.readySpell(at: 2, .rightAttack) == "Flames")
        #expect(host.fakeMagic.menuLines.useKnownSpellLineCalls.map(\.index) == [2])
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<ShoutMenuText>.vanilla
        host.fakeMagic.magicMenu.readyShoutResult = "Fire Breath"
        #expect(screens.readySpell(at: (1 << 20) + 3, .rightAttack) == "Fire Breath")
        #expect(host.fakeMagic.magicMenu.readyShoutCalls.map(\.index) == [3])
    }
}

/// The book menu's spell tomes reach the magic port.
@MainActor
struct SpellTomeWitnessTests {
    @Test func onlyAKnownSpellShowsTheTomesLine() {
        let host = MenuHost()
        let screens = MenuScreensWorldAdapter(game: host)
        let lines = host.fakeMagic.menuLines
        #expect(!screens.readTome(FormID(0x20), from: .player))
        lines.readTomeLineResult = ""
        #expect(screens.readTome(FormID(0x20), from: .player))
        #expect(host.fakeHud.showNotificationCalls.isEmpty)
        lines.readTomeLineResult = "You already know Healing."
        #expect(screens.readTome(FormID(0x20), from: .player))
        #expect(host.fakeHud.showNotificationCalls == ["You already know Healing."])
    }
}
