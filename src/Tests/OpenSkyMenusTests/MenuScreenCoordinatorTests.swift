// The small menu screens with their text panels: training, books, help, the spell and
// gift lists, and crafting. Each test drives keys and checks what the world was asked.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct MenuScreenCoordinatorTests {
    private static let trainer = ReferenceKey(
        resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x13BB9)
    )

    private static func card(level: Int) -> TrainingCard {
        TrainingCard(
            skill: ("One-handed", level), progress: 0.5, trainer: ("Amren", 50),
            sessions: (0, 5), price: (250, 1000)
        )
    }

    @Test func trainingTrainsOnAcceptAndShowsARefusal() {
        let world = FakeMenuScreenWorld()
        world.cards[Self.trainer] = Self.card(level: 20)
        let menu = TrainingMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.open(trainer: Self.trainer))
        menu.route(.button(.accept))
        #expect(menu.card?.skillLevel == 21)
        #expect(menu.lastResult == "Trained to 21")
        world.trainRefusal = "You cannot train higher."
        menu.route(.button(.accept))
        #expect(menu.lastResult == "Refused: You cannot train higher.")
        #expect(menu.isOpen)
        menu.route(.button(.cancel))
        #expect(!menu.isOpen)
    }

    @Test func trainingStaysShutForAnActorThatDoesNotTrain() {
        let world = FakeMenuScreenWorld()
        let menu = TrainingMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(!menu.open(trainer: Self.trainer))
        #expect(!menu.openNearest())
        #expect(menu.lastResult == "Not opened: no trainer nearby")
    }

    @Test func aBookTeachesOnOpenAndCloses() {
        let world = FakeMenuScreenWorld()
        world.books[FormID(0x10)] = BookContent(title: "Notes", text: "<p>Hello</p>", isNote: true)
        world.bookNotice = "Your Alteration skill has increased."
        let menuMode = MenuModeController()
        let menu = BookMenuCoordinator(menuMode: menuMode, world: world)
        #expect(menu.openFirstCarried())
        #expect(world.actions == ["read 16"])
        #expect(world.hudLines == ["Your Alteration skill has increased."])
        #expect(menuMode.topMenu == BookMenuCoordinator.identifier)
        menu.route(.button(.cancel))
        #expect(menuMode.topMenu == nil)
        #expect(!menu.isBook(FormID(0x11)))
    }

    @Test func aBookReadWhereItLiesIsStolenOnAccept() {
        let world = FakeMenuScreenWorld()
        world.books[FormID(0x10)] = BookContent(title: "Notes", text: "Hello", isNote: false)
        let menu = BookMenuCoordinator(menuMode: MenuModeController(), world: world)
        var taken = 0
        let offer = BookTakeOffer(isTheft: true) { taken += 1 }
        #expect(menu.open(item: FormID(0x10), takeOffer: offer))
        #expect(menu.takeButton == .steal)
        menu.route(.button(.accept))
        #expect(taken == 1)
        #expect(menu.lastResult == "Stole: Notes")
        #expect(!menu.isOpen)
        #expect(menu.takeButton == .hidden)
    }

    @Test func aBookThatCannotBeTakenShowsNoTakeButton() {
        let world = FakeMenuScreenWorld()
        world.books[FormID(0x10)] = BookContent(
            title: "Ledger", text: "Hello", isNote: false, canBeTaken: false
        )
        let menu = BookMenuCoordinator(menuMode: MenuModeController(), world: world)
        var taken = 0
        let offer = BookTakeOffer(isTheft: false) { taken += 1 }
        #expect(menu.open(item: FormID(0x10), takeOffer: offer))
        #expect(menu.takeButton == .hidden)
        menu.route(.button(.accept))
        #expect(taken == 0)
    }

    @Test func helpOpensTheFirstTopic() {
        let world = FakeMenuScreenWorld()
        world.topics["HelpAlchemyLong"] = HelpTopic(
            title: "Alchemy",
            text: "Press [Activate]."
        )
        let menu = TutorialMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.openFirstTopic())
        #expect(menu.isOpen)
        #expect(HelpTopic.isTopic(editorID: "HelpAlchemyLong"))
        #expect(!HelpTopic.isTopic(editorID: "HelpAlchemyShort"))
    }

    @Test func magicReadiesTheSelectedSpellInEitherHand() {
        let world = FakeMenuScreenWorld()
        world.categories = [ItemListCategory(label: "All", rows: [
            ItemListRow(tag: 0, name: "Flames"), ItemListRow(tag: 1, name: "Healing")
        ])]
        let menu = MagicMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.open())
        menu.route(.move(.down))
        menu.route(.button(.accept))
        menu.route(.button(.xButton))
        #expect(world.actions == ["ready 1 right", "ready 1 left"])
        #expect(menu.lastResult == "Readied")
    }

    @Test func theUnlockKeyOnAShoutAsksBeforeASoulIsSpent() {
        let world = FakeMenuScreenWorld()
        world.categories = [ItemListCategory(label: "All", rows: [
            ItemListRow(tag: 7, name: "Unrelenting Force"), ItemListRow(
                tag: 8,
                name: "Whirlwind Sprint"
            )
        ])]
        world.shoutSteps = [7: .ask("Spend Soul?"), 8: .refuse("Dragon Souls are required.")]
        let menu = MagicMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.open())
        menu.route(.button(.xButton))
        #expect(world.questions.map(\.text) == ["Spend Soul?"])
        world.questions.first?.answer(true)
        #expect(world.actions == ["unlock 7"])
        menu.route(.move(.down))
        menu.route(.button(.xButton))
        #expect(world.hudLines == ["Dragon Souls are required."])
        menu.route(.button(.accept))
        #expect(world.actions == ["unlock 7", "ready 8 right"])
    }

    @Test func giftGivesTheSelectedItem() {
        let world = FakeMenuScreenWorld()
        world.nearestTrainer = Self.trainer
        world.categories = [ItemListCategory(label: "All", rows: [
            ItemListRow(tag: 0x12EB7, name: "Iron Dagger", count: 2)
        ])]
        let menu = GiftMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.openNearest())
        menu.route(.button(.accept))
        #expect(world.actions == ["give 77495 true"])
        world.giftRefusalText = "The item is too heavy to carry."
        menu.route(.button(.accept))
        #expect(world.actions == ["give 77495 true"])
        #expect(world.hudLines == ["The item is too heavy to carry."])
        #expect(menu.auxiliary() == nil)
        #expect(menu.slider(1, accepted: nil) == "No slider")
        menu.requestClose()
        #expect(!menu.isOpen)
    }

    @Test func aGiftFilterKeepsMatchingHonestItems() {
        let food = ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x8CDEA))
        let bread = ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x65C9F))
        let request = GiftMenuRequest(giving: true, filter: [food])
        #expect(request.shows(stolen: false, identities: [bread, food]))
        #expect(!request.shows(stolen: true, identities: [bread, food]))
        #expect(!request.shows(stolen: false, identities: [bread]))
        #expect(GiftMenuRequest(giving: true).shows(stolen: false, identities: []))
    }

    @Test func aGiftListShowsEachCopysNameAndLeavesOutStolenCopies() {
        func entry(_ item: UInt32, _ name: String, count: Int32, stolen: Int32 = 0)
            -> InventoryMenuEntry
        {
            InventoryMenuEntry(
                item: FormID(item), name: name, count: count, weight: 1, value: 1,
                isEquipped: false, family: .weapon, stolenCount: stolen
            )
        }
        let items = InventoryMenuModel(
            allEntries: [
                entry(0x10, "Iron Sword", count: 3, stolen: 1),
                entry(0x10, "Iron Sword (Fine)", count: 1),
                entry(0x11, "Silver Ring", count: 1, stolen: 1)
            ],
            categories: [], carriedWeight: 0, gold: 0
        )
        let honest = items.giftRows(for: GiftMenuRequest(giving: true)) { _ in [] }
        #expect(honest.map(\.name) == ["Iron Sword", "Iron Sword (Fine)"])
        #expect(honest.map(\.count) == [2, 1])
        #expect(honest.map(\.tag) == [0x10, 0x10])
        let all = items.giftRows(
            for: GiftMenuRequest(giving: true, showsStolenItems: true)
        ) { _ in [] }
        #expect(all.map(\.count) == [3, 1, 1])
    }

    @Test func craftingListsWhatCanBeMadeFirstAndClosesTheStation() {
        let world = FakeMenuScreenWorld()
        let menu = CraftingMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(!menu.open())
        world.craftingStationName = "Forge"
        world.craftingRecipes = [
            CraftingMenuRecipe(
                id: ResolvedFormID(plugin: "Skyrim.esm", objectID: 1), name: "Steel Sword",
                canMake: false
            ),
            CraftingMenuRecipe(
                id: ResolvedFormID(plugin: "Skyrim.esm", objectID: 2), name: "Iron Dagger",
                canMake: true
            )
        ]
        #expect(menu.open())
        #expect(menu.model.categories.map(\.label) == ["Can make", "All"])
        #expect(menu.model.rows.map(\.name) == ["Iron Dagger"])
        menu.route(.button(.accept))
        #expect(world.questions.map(\.text) == [CraftingButtonText.confirmCreate.fallback])
        world.questions[0].answer(true)
        #expect(world.actions == ["craft 2"])
        menu.route(.button(.cancel))
        #expect(world.actions.last == "close station")
    }

    @Test func craftingTabsFollowTheForgeOrderNotTheRecipeOrder() {
        let world = FakeMenuScreenWorld()
        let menu = CraftingMenuCoordinator(menuMode: MenuModeController(), world: world)
        world.craftingStationName = "Forge"
        world.craftingRecipes = [
            CraftingMenuRecipe(
                id: ResolvedFormID(plugin: "Skyrim.esm", objectID: 1), name: "Steel Sword",
                canMake: true, category: "STEEL", categoryRank: 6
            ),
            CraftingMenuRecipe(
                id: ResolvedFormID(plugin: "Skyrim.esm", objectID: 2), name: "Iron Dagger",
                canMake: true, category: "IRON", categoryRank: 3
            )
        ]
        #expect(menu.open())
        #expect(menu.model.categories.map(\.label) == ["Can make", "All", "IRON", "STEEL"])
    }

    @Test func anImproveBenchHasOneTabNamedForWhatItImproves() {
        let world = FakeMenuScreenWorld()
        let menu = CraftingMenuCoordinator(menuMode: MenuModeController(), world: world)
        world.craftingStationName = "Armor Smithing: Improve"
        world.craftingStation = CraftingStationInfo(
            keywords: [], skill: nil, improves: true, improvesArmor: true
        )
        world.craftingRecipes = [CraftingMenuRecipe(
            id: ResolvedFormID(plugin: "Skyrim.esm", objectID: 1), name: "Iron Helmet",
            canMake: true
        )]
        #expect(menu.open())
        #expect(menu.model.categories.map(\.label) == ["ARMOR"])
    }

    /// At a lab the rows are the carried ingredients: E chooses one, R brews.
    @Test func anAlchemyLabListsIngredientsToChooseAndBrew() {
        let world = FakeMenuScreenWorld()
        let menu = CraftingMenuCoordinator(menuMode: MenuModeController(), world: world)
        world.craftingStationName = "Alchemy Lab"
        world.alchemyIngredients = [
            CraftingMenuIngredient(id: FormID(0x10), name: "Wheat", isChosen: false),
            CraftingMenuIngredient(id: FormID(0x11), name: "Blue Mountain Flower", isChosen: true)
        ]
        #expect(menu.open())
        #expect(menu.model.categories.map(\.label) == ["INGREDIENTS", "Chosen"])
        #expect(menu.model.rows.map(\.name) == ["Wheat", "Blue Mountain Flower"])
        menu.route(.button(.accept))
        menu.route(.button(.xButton))
        #expect(world.actions == ["toggle 16", "brew"])
        menu.route(.button(.yButton))
        #expect(world.actions.last == "toggle 17")
        menu.route(.button(.cancel))
        #expect(world.questions.map(\.text) == [CraftingButtonText.quitAlchemy.fallback])
        #expect(menu.isOpen)
        world.questions[0].answer(true)
        #expect(!menu.isOpen)
    }
}
