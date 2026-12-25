// The 3D item of the magic, gift, and crafting menus: which model the selected row shows.
// See docs/skyrim/ui/item-preview.md#which-model.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import simd
import Testing

@MainActor
struct ItemListMenuPreviewTests {
    private static let art = ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x50)

    private static func world() throws -> (world: FakeMenuScreenWorld, port: FakeRendererPort) {
        let port = try #require(FakeRendererPort())
        let world = FakeMenuScreenWorld()
        world.renderer = port
        world.itemModels = [
            FormID(1): ItemPreviewModel(path: "a.nif"), FormID(2): ItemPreviewModel(path: "b.nif")
        ]
        world.displayObjectModels = [art: "a.nif"]
        return (world, port)
    }

    private static func preview(_ style: ItemPreviewStyle) -> ItemPreviewControls {
        ItemPreviewControls(
            presenter: InventoryItemPreviewPresenterTests.presenter(style: style)
        ) { ItemPreviewLook(sensitivity: 0.5, invertsTilt: false) }
    }

    private static func shown(_ menu: ItemListMenuScreen, at now: Double) -> String? {
        menu.tick(now: now)
        return menu.previewReadout?.modelPath
    }

    @Test func theMagicMenuShowsTheDisplayObjectWithoutLight() throws {
        let (world, port) = try Self.world()
        var spell = ItemListRow(tag: 0, name: "Flames")
        spell.displayObject = Self.art
        world.categories = [ItemListCategory(
            label: "All", rows: [spell, ItemListRow(tag: 1, name: "Bare")]
        )]
        let menu = MagicMenuCoordinator(
            menuMode: MenuModeController(), world: world, itemPreview: Self.preview(.magic)
        )
        #expect(Self.shown(menu, at: 0) == nil)
        menu.open()
        #expect(Self.shown(menu, at: 1) == "meshes\\a.nif")
        #expect(port.isBookModelUnderMenu && port.bookModelLights.isEmpty)
        menu.switchZoom()
        menu.route(.move(.down))
        #expect(Self.shown(menu, at: 2) == nil, "a spell without a display object")
        menu.route(.button(.cancel))
        #expect(!menu.isOpen && !port.isBookModelShown)
        menu.switchZoom()
        menu.lookStick(SIMD2(1, 0))
        menu.scroll(steps: 1)
        #expect(menu.previewReadout == nil)
    }

    @Test func theGiftMenuTurnsAndZoomsTheSelectedItem() throws {
        let (world, port) = try Self.world()
        world.nearestTrainer = .plugin(name: "Skyrim.esm", objectID: 0x13BB9)
        world.categories = [ItemListCategory(label: "All", rows: [
            ItemListRow(tag: 1, name: "Iron Dagger")
        ])]
        let preview = Self.preview(.items)
        let menu = GiftMenuCoordinator(
            menuMode: MenuModeController(), world: world, itemPreview: preview
        )
        #expect(menu.openNearest())
        #expect(Self.shown(menu, at: 0) == "meshes\\a.nif")
        #expect(!port.isBookModelUnderMenu && port.bookModelLights.count == 1)

        menu.handle(.itemHeld(true))
        menu.route(.pointer(deltaX: 10, deltaY: 0))
        let dragged = preview.presenter.preview.turn
        #expect(dragged != InventoryItemPreview.unturned)
        menu.lookStick(SIMD2(1, 0))
        menu.tick(now: 1)
        #expect(preview.presenter.preview.turn != dragged)

        menu.handle(.zoomStep(1))
        #expect(preview.isZooming)
        menu.route(.button(.accept))
        menu.route(MenuPointerEvent(.pressed, location: .zero, viewSize: SIMD2(1, 1)))
        menu.tick(now: 2)
        menu.route(.button(.cancel))
        #expect(menu.isOpen && world.actions.isEmpty, "the zoom keeps the keys")
        menu.tick(now: 3)
        #expect(menu.previewReadout?.zoom == 0)
        menu.switchZoom()
        menu.tick(now: 4)
        menu.switchZoom()
        menu.tick(now: 5)
        menu.scroll(steps: 1)
        menu.route(MenuPointerEvent(.moved, location: .zero, viewSize: SIMD2(1, 1)))
        menu.route(.button(.cancel))
        #expect(!menu.isOpen && !port.isBookModelShown)
    }

    private static func crafting(_ world: FakeMenuScreenWorld) -> CraftingMenuCoordinator {
        world.craftingStationName = "Station"
        let menu = CraftingMenuCoordinator(
            menuMode: MenuModeController(), world: world, itemPreview: preview(.crafting)
        )
        menu.open()
        return menu
    }

    /// The mouse calls of the list movies and of the crafting movie.
    @Test(arguments: [true, false])
    func theMoviesItemCallsReachTheMenu(isCrafting: Bool) throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let events = MenuMovieEventLog<ItemListMovieEvent>()
        if isCrafting {
            CraftingMenuMovieBridge.prepare(runtime: runtime) { events.append($0) }
        } else {
            ItemListMenuMovieBridge.prepare(runtime: runtime) { events.append($0) }
        }
        runtime.callHost("StartMouseRotation", arguments: [])
        runtime.callHost("StopMouseRotation", arguments: [])
        runtime.callHost("ZoomItemModel", arguments: [.number(-1)])
        #expect(events.events == [.itemHeld(true), .itemHeld(false), .zoomStep(-1)])
    }

    @Test func aPlainListShowsNoModel() {
        let list = ItemListMenuScreen(
            identifier: "List", movie: ItemListScreenMovie(path: "", title: "", hint: ""),
            menuMode: MenuModeController(), layer: (nil, nil), world: nil
        )
        #expect(list.previewModel() == nil)
        #expect(list.previewReadout == nil)
    }

    @Test func aRecipeShowsWhatItMakes() throws {
        let (world, _) = try Self.world()
        var recipe = CraftingMenuRecipe(id: Self.art, name: "Dagger", canMake: true)
        recipe.created = FormID(2)
        world.craftingRecipes = [recipe]
        let menu = Self.crafting(world)
        #expect(Self.shown(menu, at: 0) == "meshes\\b.nif")
        #expect(CraftingMenuPreview(
            owner: CraftingMenuCoordinator(menuMode: MenuModeController())
        ).model() == nil)
    }

    @Test func anAlchemyLabShowsTheSelectedIngredient() throws {
        let (world, _) = try Self.world()
        world.alchemyIngredients = [
            CraftingMenuIngredient(id: FormID(1), name: "Wheat", isChosen: false),
            CraftingMenuIngredient(id: FormID(2), name: "Salt", isChosen: false)
        ]
        let menu = Self.crafting(world)
        #expect(Self.shown(menu, at: 0) == "meshes\\a.nif")
        menu.route(.move(.down))
        #expect(Self.shown(menu, at: 1) == "meshes\\b.nif")
        world.potionModelItem = FormID(1)
        #expect(Self.shown(menu, at: 2) == "meshes\\a.nif", "a ready potion stays")
        menu.route(.move(.up))
        #expect(Self.shown(menu, at: 3) == "meshes\\a.nif")
    }

    /// The item with its enchantment stays in every list but Disenchant.
    @Test func theEnchanterShowsEachRowAndThenTheChosenItem() throws {
        let (world, port) = try Self.world()
        var choices = EnchanterChoices()
        choices.disenchantable = [EnchanterItem(id: FormID(1), name: "Ring of Fire")]
        choices.enchantable = [EnchanterItem(id: FormID(2), name: "Iron Sword")]
        var fire = EnchanterBase(
            key: .plugin(name: "Skyrim.esm", objectID: 3), name: "Fire Damage"
        )
        fire.displayObject = Self.art
        choices.enchantments = [fire]
        choices.gems = [EnchanterGem(item: FormID(1), soul: 5, name: "Soul Gem (Grand)")]
        world.enchanterChoices = choices
        let menu = Self.crafting(world)
        #expect(Self.shown(menu, at: 0) == "meshes\\a.nif")
        menu.route(.move(.right))
        #expect(Self.shown(menu, at: 1) == "meshes\\b.nif")
        menu.route(.move(.right))
        #expect(Self.shown(menu, at: 2) == "meshes\\a.nif")
        #expect(port.isBookModelUnderMenu)
        menu.route(.button(.accept))
        menu.route(.move(.right))
        #expect(Self.shown(menu, at: 3) == "meshes\\a.nif")
        #expect(!port.isBookModelUnderMenu)

        menu.route(.move(.left))
        menu.route(.move(.left))
        menu.route(.button(.accept))
        menu.route(.move(.right))
        #expect(Self.shown(menu, at: 4) == "meshes\\b.nif", "item and effect are chosen")
        #expect(!port.isBookModelUnderMenu)
        menu.route(.move(.right))
        #expect(Self.shown(menu, at: 5) == "meshes\\b.nif")
        for _ in 0 ..< 3 {
            menu.route(.move(.left))
        }
        #expect(Self.shown(menu, at: 6) == "meshes\\a.nif")
    }
}
