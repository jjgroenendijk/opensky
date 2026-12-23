// The enchanter's and the lab's card and line, and the refusal of a charge that is too
// small.

import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct CraftingEnchanterCardTests {
    private static let sword = FormID(2)
    private let world = FakeMenuScreenWorld()

    private func card(_ name: String, value: Int32) -> InventoryItemCard {
        InventoryItemCard(layout: .weapon, name: name, kind: "Weapon", value: value, weight: 9)
    }

    private func enchanter() throws -> CraftingMenuCoordinator {
        world.craftingStationName = "Enchanting: Choose"
        var choices = EnchanterChoices()
        choices.disenchantable = [EnchanterItem(id: FormID(1), name: "Ring of Fire")]
        choices.enchantable = [EnchanterItem(id: Self.sword, name: "Iron Sword")]
        var fire = EnchanterBase(
            key: .plugin(name: "Skyrim.esm", objectID: 3), name: "Fire Damage"
        )
        fire.effects = "Burns for 10"
        choices.enchantments = [fire]
        var gem = EnchanterGem(item: FormID(4), soul: 5, name: "Soul Gem (Grand)")
        gem.soulName = "Grand"
        choices.gems = [gem]
        world.enchanterChoices = choices
        world.itemCards = [
            FormID(1): card("Ring of Fire", value: 100),
            Self.sword: card("Iron Sword (Fine)", value: 25),
            FormID(4): InventoryItemCard(
                layout: .soulGem, name: "Soul Gem", kind: "Soul Gem", value: 500, weight: 0.5
            )
        ]
        world.enchanterPreview.effects = "Burns for 8"
        world.enchanterPreview.uses = 96
        world.enchanterPreview.chargePercent = 98.5
        world.enchanterPreview.addedValue = 40
        let menu = CraftingMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open()
        try menu.publishMovie(MenuMovieCallLog.emptyRuntime())
        return menu
    }

    @Test func eachListShowsItsOwnCardUntilTheItemIsReady() throws {
        let menu = try enchanter()
        #expect(menu.cardInfo()?["name"] == .string("Ring of Fire"))
        #expect(menu.cardInfo()?["totalCharges"] == nil, "a normal card")

        menu.route(.move(.right))
        let item = try #require(menu.cardInfo())
        #expect(item["type"] == .integer(CraftingMenuMovieBridge.craftEnchantingCardType))
        #expect(item["name"] == .string("Iron Sword (Fine)"))
        #expect(item["value"] == .integer(25))
        #expect(item["totalCharges"] == .integer(96))
        #expect(item["usedCharge"] == .number(98.5))

        menu.route(.move(.right))
        #expect(menu.cardInfo()?["name"] == .string("Fire Damage"))
        #expect(menu.cardInfo()?["effects"] == .string("Burns for 10"))
        menu.route(.button(.accept))
        #expect(menu.cardInfo()?["effects"] == .string("Burns for 8"), "the real strength")

        menu.route(.move(.right))
        #expect(menu.cardInfo()?["soulLVL"] == .string("Grand"))
    }

    @Test func theCardShowsTheFinishedItem() throws {
        let menu = try enchanter()
        menu.route(.move(.right))
        menu.route(.button(.accept))
        menu.route(.move(.right))
        menu.route(.button(.accept))
        let made = try #require(menu.cardInfo())
        #expect(made["name"] == .string("Iron Sword (Fine)"))
        #expect(made["value"] == .integer(65))
        #expect(made["effects"] == .string("Burns for 8"))

        menu.enchanting.rename("Biter")
        #expect(menu.cardInfo()?["name"] == .string("Biter"))

        menu.route(.move(.right))
        #expect(menu.cardInfo()?["soulLVL"] == .string("Grand"), "no gem is chosen yet")
        menu.route(.button(.accept))
        #expect(menu.cardInfo()?["name"] == .string("Biter"))
        #expect(menu.cardInfo()?["soulLVL"] == nil)
    }

    @Test func theEnchantersLineFillsAPlaceForEachChoice() throws {
        let menu = try enchanter()
        let grey = { (text: String) in "<font color='#777777'>\(text)</font>" }
        #expect(menu.cardLine() == "Requires: " + grey("Item, ") + grey("Enchantment, ")
            + grey("Soul Gem"))
        menu.route(.move(.right))
        menu.route(.button(.accept))
        #expect(menu.cardLine() == "Requires: <font color='#FFFFFF'>Iron Sword, </font>"
            + grey("Enchantment, ") + grey("Soul Gem"))
        menu.route(.move(.right))
        menu.route(.button(.accept))
        world.enchanterChoices?.allowedEnchantments = 2
        #expect(menu.cardLine().contains("Fire Damage, </font>" + grey("Enchantment, ")))
    }

    @Test func theLabShowsThePotionOnceTheIngredientsMakeOne() throws {
        world.craftingStationName = "Alchemy Lab"
        let wheat = FormID(0x10)
        world.itemCards = [wheat: InventoryItemCard(
            layout: .ingredient, name: "Wheat", kind: "Ingredient", value: 5, weight: 0.1
        )]
        var chosen = CraftingMenuIngredient(id: wheat, name: "Wheat (?)", isChosen: true)
        chosen.itemName = "Wheat"
        chosen.place = 0
        world.alchemyIngredients = [chosen]
        let menu = CraftingMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open()
        try menu.publishMovie(MenuMovieCallLog.emptyRuntime())
        #expect(menu.cardInfo()?["name"] == .string("Wheat"))
        #expect(menu.cardLine() == "Requires: <font color='#FFFFFF'>Wheat, </font>"
            + "<font color='#777777'>Ingredient, </font><font color='#777777'>Optional</font>")
        world.potionCard = InventoryItemCard(
            layout: .potion, name: "Potion of Healing", kind: "Potion", value: 20, weight: 0.5
        )
        #expect(menu.cardInfo()?["name"] == .string("Potion of Healing"))
    }

    private func withItem(affordable: Int) throws -> (CraftingMenuEnchanting, ItemListRow) {
        _ = try enchanter()
        world.enchantingSliderOffer = EnchanterSlider(maximum: 10, step: 1, value: 10)
        world.affordableMagnitude = affordable
        var enchanting = CraftingMenuEnchanting()
        let tabs = try enchanting.categories(
            #require(world.enchanterChoices), texts: world.enchantingTexts
        )
        _ = enchanting.choose(tabs[1].rows[0], alternate: false, world: world) {}
        return (enchanting, tabs[2].rows[0])
    }

    @Test func aChargeTooSmallLowersTheStrengthAndSendsTheSliderBack() throws {
        var (enchanting, fire) = try withItem(affordable: 5)
        _ = enchanting.choose(fire, alternate: false, world: world) {}
        #expect(enchanting.selection.bases.count == 1)
        #expect(enchanting.selection.magnitude == 1)
        #expect(enchanting.slider?.value == 1)
        #expect(world.hudLines.isEmpty)

        _ = enchanting.slide(to: 4, accepted: nil, world: world)
        var back: EnchanterSlider?
        let refusal = EnchantingMenuText.insufficientCharge.fallback
        #expect(enchanting.slide(to: 8, accepted: nil, world: world) { back = $0 } == refusal)
        #expect(back?.value == 4)
        #expect(enchanting.shownSelection.magnitude == 4)
        #expect(world.hudLines == [refusal])
    }

    @Test func aChargeTooSmallForTheLowestStrengthRefusesTheChoice() throws {
        var (enchanting, fire) = try withItem(affordable: 0)
        let refusal = EnchantingMenuText.insufficientCharge.fallback
        #expect(enchanting.choose(fire, alternate: false, world: world) {} == refusal)
        #expect(enchanting.selection.bases.isEmpty)
        #expect(enchanting.takeSliderRequest() == nil)
        #expect(world.hudLines == [refusal])
    }
}
