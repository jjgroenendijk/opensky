// The menu a crafting station opens: its recipes, split into those the player can make
// now and the rest. At an alchemy lab it lists the carried ingredients instead, to
// choose and brew. The rules stay in the inventory feature.
// See docs/opensky/ui/crafting-menu.md#crafting-menu.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyFormatsSWF
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMenusInterface
import OpenSkyRendering

/// One recipe of the open station.
nonisolated public struct CraftingMenuRecipe: Equatable, Sendable {
    public let id: ResolvedFormID
    public let name: String
    public let canMake: Bool
    /// The title of the tab the created item goes under, such as "IRON", or nil.
    public let category: String?
    /// The tab's place in the forge's fixed tab order.
    public let categoryRank: Int
    /// The item the recipe makes, for the item card.
    public var created: FormID?
    /// The components, for the line under the item card.
    public var requirements: [CraftingLineEntry] = []

    public init(
        id: ResolvedFormID, name: String, canMake: Bool, category: String? = nil,
        categoryRank: Int = 0
    ) {
        self.id = id
        self.name = name
        self.canMake = canMake
        self.category = category
        self.categoryRank = categoryRank
    }
}

/// One carried ingredient at an alchemy lab.
nonisolated public struct CraftingMenuIngredient: Equatable, Sendable {
    public let id: FormID
    /// The name with the known effects, as the row shows it.
    public let name: String
    public let isChosen: Bool
    /// The name alone, for the line under the card.
    public var itemName = ""
    /// Its place among the chosen ingredients, in the order of choosing.
    public var place: Int?

    public init(id: FormID, name: String, isChosen: Bool) {
        self.id = id
        self.name = name
        self.isChosen = isChosen
    }
}

/// What the crafting menu needs from the app.
public protocol CraftingMenuWorld: ItemPreviewWorld {
    /// The open station's name, or nil when no station is open.
    var craftingStationName: String? { get }
    var craftingStation: CraftingStationInfo? { get }
    var craftingButtonTexts: GameSettingTexts<CraftingButtonText> { get }
    var craftingTabTexts: GameSettingTexts<CraftingTabText> { get }
    var craftingRecipes: [CraftingMenuRecipe] { get }
    /// Makes one of `recipe`; the outcome text.
    func craft(_ recipe: ResolvedFormID) -> String
    func closeCraftingStation()
    /// The carried ingredients when the open station is an alchemy lab, else nil.
    var alchemyIngredients: [CraftingMenuIngredient]? { get }
    /// The card of the potion the chosen ingredients make, or nil when they make none.
    var potionCard: InventoryItemCard? { get }
    /// The record whose model that potion has.
    var potionModelItem: FormID? { get }
    var craftingLineTexts: GameSettingTexts<CraftingLineText> { get }
    /// Chooses `ingredient`, or takes it out; the outcome text with the preview.
    func toggleIngredient(_ ingredient: FormID) -> String
    /// Brews the chosen ingredients; the outcome text.
    func brewChosenIngredients() -> String
    var enchanter: any CraftingMenuEnchanter { get }
    /// What the open station is for, the line at the top of the menu.
    var craftingDescription: String? { get }
    /// The open station's skill, for the bottom bar; nil when it trains none.
    var craftingSkill: CraftingSkillBar? { get }
    /// The card of `item` as the inventory shows it.
    func craftingItemCard(_ item: FormID) -> InventoryItemCard?
    /// Asks a yes or no question; `answer` gets true for yes.
    func confirm(_ text: String, answer: @escaping (Bool) -> Void)
    /// A message box with one OK button.
    func inform(_ text: String)
}

extension CraftingMenuWorld {
    /// Tells the player why a choice does nothing: a notice and the menu's failure sound.
    /// See docs/skyrim/items/crafting.md.
    func showRefusal(_ text: String) {
        showHUDNotification(text)
        renderer?.swfSoundPlayer?("UIActivateFail")
    }
}

/// What the crafting menu needs from the app at an arcane enchanter.
public protocol CraftingMenuEnchanter {
    /// What the open arcane enchanter offers, or nil when the station is no enchanter.
    var enchanterChoices: EnchanterChoices? { get }
    var enchantingTexts: GameSettingTexts<EnchantingMenuText> { get }
    func disenchant(_ item: FormID) -> EnchanterAnswer
    /// Why `selection` cannot be made, or nil when it can.
    func enchantRefusal(_ selection: EnchanterSelection) -> String?
    func enchant(_ selection: EnchanterSelection) -> EnchanterAnswer
    /// A weapon enchantment's magnitude slider for `selection`, or nil when it has none.
    func enchantingSlider(_ selection: EnchanterSelection) -> EnchanterSlider?
    /// What `selection` makes so far; its item and gem may be missing.
    func preview(of selection: EnchanterSelection) -> EnchanterPreview
    /// The card of the copy an enchantment goes on.
    func plainItemCard(_ item: FormID) -> InventoryItemCard?
}

public final class CraftingMenuCoordinator: ItemListMenuScreen {
    public static let identifier: MenuIdentifier = .craftingMenu
    public static let hint = "W/S: row   A/D: tab   E: make or choose   R: brew   Esc: leave"

    private(set) var recipes: [CraftingMenuRecipe] = []
    private(set) var ingredients: [CraftingMenuIngredient] = []
    var enchanting = CraftingMenuEnchanting()
    /// The enchanting slider is open in the movie, so the arrow keys move it.
    private(set) var isSliderOpen = false
    private(set) weak var world: (any CraftingMenuWorld)?
    /// Where the player types an enchanted item's name.
    public weak var nameEntry: TextEntryMenuCoordinator?

    public init(
        menuMode: MenuModeController,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any CraftingMenuWorld)? = nil,
        itemPreview: ItemPreviewControls? = nil
    ) {
        self.world = world
        super.init(
            identifier: Self.identifier,
            movie: ItemListScreenMovie(
                path: CraftingMenuMovieBridge.moviePath, title: "Crafting", hint: Self.hint
            ),
            menuMode: menuMode, layer: (movies, hud), world: world,
            itemPreview: itemPreview
        )
    }

    public var readout: MenuTextPanel {
        panel
    }

    public var skillBar: String? {
        world?.craftingSkill.map { "\($0.name) \($0.level), \(Int($0.progress * 100))%" }
    }

    public var movieState: MenuMovieState {
        MenuMovieState(isLoaded: movie.session.isLoaded, error: movie.session.error)
    }

    override var layout: ItemListMovieLayout {
        CraftingMenuMovieBridge.layout
    }

    override func previewModel() -> ItemPreviewModel? {
        CraftingMenuPreview(owner: self).model()
    }

    /// Opens the menu on the station the world has open.
    @discardableResult
    public func open() -> Bool {
        guard !isOpen else { return false }
        guard let station = world?.craftingStationName else {
            lastResult = "Not opened: no station open"
            return false
        }
        lastResult = "Open: \(station)"
        presentList()
        return true
    }

    override func loadCategories() -> [ItemListCategory] {
        if let enchanter = world?.enchanter, let choices = enchanter.enchanterChoices {
            recipes = []
            ingredients = []
            return enchanting.categories(choices, texts: enchanter.enchantingTexts)
        }
        if let carried = world?.alchemyIngredients {
            return ingredientCategories(carried)
        }
        ingredients = []
        let all = world?.craftingRecipes ?? []
        recipes = all
        let rows = all.enumerated().map { index, recipe in
            ItemListRow(tag: UInt32(index), name: recipe.name, isEquipped: recipe.canMake)
        }
        if
            let station = world?.craftingStation, station.improves,
            let texts = world?.craftingTabTexts
        {
            return [ItemListCategory(
                label: texts[station.improvesArmor ? .armor : .weapons],
                rows: rows
            )]
        }
        var titles: [String] = []
        for recipe in all.sorted(by: { $0.categoryRank < $1.categoryRank }) {
            if let title = recipe.category, !titles.contains(title) {
                titles.append(title)
            }
        }
        let tabs = titles.map { title in
            ItemListCategory(
                label: title,
                rows: zip(all, rows).filter { $0.0.category == title }.map(\.1)
            )
        }
        return [
            ItemListCategory(label: "Can make", rows: rows.filter(\.isEquipped)),
            ItemListCategory(label: "All", rows: rows)
        ] + tabs
    }

    /// A chosen ingredient shows as equipped, as the vanilla lab marks it.
    private func ingredientCategories(_ carried: [CraftingMenuIngredient]) -> [ItemListCategory] {
        recipes = []
        ingredients = carried
        let rows = carried.enumerated().map { index, ingredient in
            ItemListRow(tag: UInt32(index), name: ingredient.name, isEquipped: ingredient.isChosen)
        }
        return [
            ItemListCategory(
                label: (world?.craftingTabTexts ?? .vanilla)[.ingredients], rows: rows
            ),
            ItemListCategory(label: "Chosen", rows: rows.filter(\.isEquipped))
        ]
    }

    override func choose(_ row: ItemListRow, alternate: Bool) -> String {
        if let world, world.enchanter.enchanterChoices != nil {
            let text = enchanting.choose(row, alternate: alternate, world: world) { [weak self] in
                self?.reload()
            }
            if let slider = enchanting.takeSliderRequest() {
                movie.publish { CraftingMenuMovieBridge.showSlider(slider, runtime: $0) }
                isSliderOpen = true
                let magnitude = "magnitude \(slider.value) of \(slider.maximum)"
                return "\(text); \(magnitude), \(slider.uses) uses"
            }
            return text
        }
        if !ingredients.isEmpty || world?.alchemyIngredients != nil {
            if alternate {
                return world?.brewChosenIngredients() ?? "No game"
            }
            guard ingredients.indices.contains(Int(row.tag)) else { return "No ingredient" }
            return world?.toggleIngredient(ingredients[Int(row.tag)].id) ?? "No game"
        }
        guard let world, recipes.indices.contains(Int(row.tag)) else { return "No recipe" }
        let mode = mode
        if mode == .create, alternate {
            return "Nothing to craft"
        }
        return make(recipes[Int(row.tag)], improving: mode == .improve, world: world)
    }

    /// Asks before a recipe the player can make; a refused one shows the game's notice.
    private func make(
        _ recipe: CraftingMenuRecipe, improving: Bool, world: any CraftingMenuWorld
    ) -> String {
        guard recipe.canMake else {
            let refusal = world.craft(recipe.id)
            world.showRefusal(refusal)
            return refusal
        }
        let texts = world.craftingButtonTexts
        world.confirm(texts[improving ? .confirmImprove : .confirmCreate]) { [weak self] yes in
            guard yes else { return }
            self?.lastResult = world.craft(recipe.id)
            self?.reload()
        }
        return "Asked to make \(recipe.name)"
    }

    override func slider(_ value: Int, accepted: Bool?) -> String {
        guard let world, mode == .enchanting else { return "No slider" }
        isSliderOpen = accepted == nil
        let text = enchanting.slide(to: value, accepted: accepted, world: world) { slider in
            movie.publish { CraftingMenuMovieBridge.showSlider(slider, runtime: $0) }
        }
        movie.publish { [weak self] in self?.publishCard($0) }
        return text
    }

    override func handleKey(_ event: MenuInputEvent) {
        guard isSliderOpen else {
            super.handleKey(event)
            return
        }
        movie.publish { ItemCardSubMenuBridge.handle(event, runtime: $0) }
    }

    /// Alchemy clears the chosen ingredients; enchanting names the item to make.
    override func auxiliary() -> String? {
        guard let world else { return nil }
        switch mode {
        case .alchemy:
            let chosen = ingredients.filter(\.isChosen)
            guard !chosen.isEmpty else { return nil }
            for ingredient in chosen {
                _ = world.toggleIngredient(ingredient.id)
            }
            return "Cleared the chosen ingredients"
        case .enchanting:
            guard enchanting.selection.isComplete, model.selectedCategory != 0 else { return nil }
            let title = world.craftingButtonTexts[.enterItemName]
            nameEntry?.open(
                title: title, limit: CraftingMenuEnchanting.nameLimit
            ) { [weak self] name in
                guard let self else { return }
                let session = movie.session
                enchanting.rename(
                    name, allowed: session.validNameCharacters, language: session.nameLanguage
                )
            }
            return "Naming the item"
        case .create, .improve:
            return nil
        }
    }

    /// The lab asks every time; the enchanter asks once something is chosen.
    override func requestClose() {
        guard let world else { return close() }
        let question: CraftingButtonText? = switch mode {
        case .alchemy: .quitAlchemy
        case .enchanting: enchanting.hasChoice ? .quitEnchanting : nil
        case .create, .improve: nil
        }
        guard let question else { return close() }
        world.confirm(world.craftingButtonTexts[question]) { [weak self] yes in
            if yes {
                self?.close()
            }
        }
    }

    /// While the slider is open only the card changes: a list redraw takes the focus
    /// from the slider.
    override func publishMovie(_ runtime: SWFMovieRuntime) {
        if !isSliderOpen {
            super.publishMovie(runtime)
            CraftingMenuMovieBridge.publish(buttons, runtime: runtime)
            publishHeader(runtime)
        }
        publishCard(runtime)
    }

    override func prepareMovie(
        _ runtime: SWFMovieRuntime,
        post: @escaping @MainActor @Sendable (ItemListMovieEvent) -> Void
    ) {
        CraftingMenuMovieBridge.prepare(runtime: runtime, onEvent: post)
    }

    override func activateMovie(_ runtime: SWFMovieRuntime) {
        let station = world?.craftingStationName ?? ""
        CraftingMenuMovieBridge.activate(station: station, buttons: buttons, runtime: runtime)
        publishHeader(runtime)
    }

    override func didClose() {
        recipes = []
        ingredients = []
        enchanting = CraftingMenuEnchanting()
        world?.closeCraftingStation()
    }
}

extension CraftingMenuCoordinator {
    var mode: CraftingMenuMode {
        if world?.enchanter.enchanterChoices != nil {
            return .enchanting
        }
        if world?.alchemyIngredients != nil {
            return .alchemy
        }
        return world?.craftingStation?.improves == true ? .improve : .create
    }

    var buttons: CraftingMenuButtons {
        let mode = mode
        var state = CraftingMenuButtons.State(mode: mode, hasRow: model.selected != nil)
        switch mode {
        case .alchemy:
            state.rowIsMarked = model.selected?.isEquipped == true
            state.chosenCount = ingredients.count { $0.isChosen }
        case .enchanting:
            state.rowIsMarked = model.selected.map(enchanting.isDestroyRow) ?? false
            state.onDisenchantTab = model.selectedCategory == 0
            state.canRename = enchanting.selection.isComplete
        case .create, .improve:
            break
        }
        return CraftingMenuButtons.make(state, texts: world?.craftingButtonTexts ?? .vanilla)
    }
}

/// The arcane enchanter's card and the line under it.
@MainActor
struct CraftingEnchanterCard {
    let owner: CraftingMenuCoordinator
}
