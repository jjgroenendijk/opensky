// The inventory menu: opening it pushes the menu stack, which pauses world sim
// and routes keyboard input here. The row list is `InventoryMenuModel`, the
// vanilla movie is `InventoryMenuMovieBridge`, and every action calls the same
// `InventoryCoordinator` method the Items readout calls.
// See docs/skyrim/ui/inventory-menu.md.

import Foundation
import OpenSkyCells
import OpenSkyCombat
import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagic
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld

/// What `InventoryMenuController` reads from the session. `GameViewController` conforms.
@MainActor
protocol InventoryMenuHost: MenuInputConsumer, SendableMetatype {
    var gameSession: (any GameSessionPort)? { get }
    var mapWorld: any MapWorldPort { get }
    var magic: any MagicPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var combat: any CombatPort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var menuMode: any MenuModePort { get }
    var menuScreens: any MenuScreensPort { get }
    var renderer: (any RendererPort)? { get }
    var swfMovies: any SWFMovieSourcePort { get }
}

/// Holds the inventory menu's row list and movie state for `game`.
final class InventoryMenuController {
    static let identifier = MenuIdentifier.inventoryMenu
    /// Frames the movie's own fade needs to settle, measured on the install.
    static let activationTicks = 20

    unowned let game: any InventoryMenuHost
    let itemDetails: InventoryMenuItemDetails
    private(set) var isOpen = false
    var model = InventoryMenuModel.empty
    /// On by default, so play mode draws the menu. The HUD is suspended while
    /// the movie holds the single SWF layer.
    private(set) var movieEnabled = true
    var lastActionText: String?
    let movie: MenuMovieSession
    /// The 3D item beside the list. Off leaves the world behind the menu bare.
    var previewEnabled = true
    let itemPreview: ItemPreviewControls
    /// Reads the player's numbers for the bar.
    private let readBar: () -> ItemMenuBar
    private var bar = ItemMenuBar()
    /// The movie's own quantity slider is open, so keys go to the movie.
    var movieQuantityOpen = false
    /// Set by a movie answer to `DropItem`, so a drop the movie ignored falls back.
    var movieAnsweredDrop = false
    /// The movie starts again after a book, with the panel of rows open.
    var returnsToRows = false

    init(
        game: any InventoryMenuHost, itemPreview: ItemPreviewControls,
        itemDetails: InventoryMenuItemDetails, bar: @escaping () -> ItemMenuBar
    ) {
        self.game = game
        self.itemDetails = itemDetails
        self.itemPreview = itemPreview
        readBar = bar
        movie = MenuMovieSession(
            movies: game.swfMovies, hud: game.hud, label: "inventory menu movie",
            logger: Self.logger
        ) { [unowned game] in game.renderer }
    }

    // MARK: - Lifecycle

    func open() {
        guard !isOpen else { return }
        isOpen = true
        returnsToRows = false
        itemPreview.menuOpened()
        // The movie opens on its category list, which shows no item.
        itemPreview.movieShowsItem = false
        refreshModel()
        game.menuMode.inputConsumer = game
        game.menuMode.present(Self.identifier)
        if movieEnabled {
            startMovie()
        }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        model.quantity = nil
        movieQuantityOpen = false
        game.menuMode.dismiss(Self.identifier)
        movie.stop()
        itemPreview.menuClosed(renderer: game.renderer)
    }

    /// Re-reads the player's inventory. Every change calls this, so the row
    /// list and the movie cannot drift apart.
    func refreshModel() {
        guard let inventory = game.inventory.runtime?.inventory else {
            model = .empty
            return
        }
        var refreshed = InventoryMenuModel.build(
            holder: .player, runtime: inventory,
            categories: InventoryMenuCategory.tabs(
                texts: itemDetails.menuTexts, favourites: true
            ),
            favourites: game.inventory.favouriteItems.playerFavourites,
            naming: { [cards = game.inventory.itemCards] in cards.shownName(of: $0, copy: $1) }
        )
        refreshed.carriedWeight = game.inventory.armourWeights.playerCarriedWeight
        refreshed.soulTexts = itemDetails.menuTexts.souls
        refreshed.markQuestItems(game.inventory.scriptItems.questItems)
        refreshed.hide(game.inventory.scriptItems.hiddenItems)
        if !model.categories.isEmpty {
            refreshed.selectCategory(model.selectedCategoryIndex)
            refreshed.select(model.selectedIndex)
        }
        refreshed.quantity = model.quantity
        if let items = game.inventory.itemDefinitions {
            refreshed.markBestInClass(BestInClass(items: items, stats: game.combat.shownGearStats))
        }
        model = refreshed
        bar = readBar()
        publishModel()
    }

    private func publishModel() {
        let model = model
        let item = model.selectedEntry?.item
        let stats = game.combat.shownGearStats
        var card = InventoryMenuMovieBridge.card(for: model.selectedEntry, stats: stats) {
            itemDetails.card(for: $0)
        }
        let numbers = GearNumbers(items: game.inventory.itemDefinitions, stats: stats)
        card = bar.comparing(card, with: model.selectedEntry, numbers: numbers)
        let (shown, bar) = (card, bar)
        let charge = itemDetails.chargePercent(of: item)
        movie.publish {
            InventoryMenuMovieBridge.publish(model, runtime: $0)
            InventoryMenuMovieBridge.publishItemCard(shown, charge: charge, runtime: $0)
            bar.publish(runtime: $0)
        }
    }

    // MARK: - Movie

    /// Brings the vanilla movie up in place of the gameplay HUD.
    private func startMovie() {
        movie.start(MenuMovie(
            path: InventoryMenuMovieBridge.moviePath,
            activationTicks: Self.activationTicks,
            prepare: InventoryMenuMovieBridge.prepare(runtime:),
            activate: { [weak self] runtime in
                InventoryMenuMovieBridge.activate(runtime: runtime) { [weak self] action in
                    self?.apply(action)
                }
            },
            didLoad: { [weak self] in
                // The movie opens on its category list; right or accept opens the rows.
                self?.publishModel()
                self?.returnToRows()
            }
        ))
    }

    /// The panel's slide moves the selection, so the rows are written again after it.
    private func returnToRows() {
        guard returnsToRows else { return }
        returnsToRows = false
        movie.publish { ItemCardSubMenuBridge.showItemsList(runtime: $0) }
        publishModel()
    }

    // MARK: - Input

    /// Without a movie the row list moves itself, so the menu works with no
    /// install-side movie.
    func route(_ event: MenuInputEvent) {
        guard isOpen else { return }
        if case let .pointer(right, down) = event {
            itemPreview.drag(right: right, down: down)
            return
        }
        guard !itemPreview.zoomTakes(event, movie: movie) else { return }
        if movieQuantityOpen {
            routeMovieQuantity(event)
            return
        }
        if model.quantity != nil {
            routeQuantity(event)
            return
        }
        switch event {
        case .button(.cancel):
            close()
        case .pointer, .release, .activate:
            return
        case let .move(direction):
            move(direction)
        case .button(.accept) where !showsItems:
            move(.right)
        case .button:
            guard showsItems else { return }
            routeItemKey(event)
        }
    }

    /// The cursor goes to the movie, whose rows select on hover and act on a press.
    func route(_ event: MenuPointerEvent) {
        guard isOpen, !itemPreview.isZooming else { return }
        guard movie.isLoaded else {
            if event.phase == .pressed {
                route(.button(.accept))
            }
            return
        }
        movie.publish { TitleMenuMovieBridge.handle(event, runtime: $0) }
        adoptMovieSelection()
    }

    func adoptMovieSelection() {
        guard isOpen, let runtime = movie.loadedRenderer?.swfRuntime else { return }
        let before = (model.selectedCategoryIndex, model.selectedIndex)
        InventoryMenuMovieBridge.adoptSelection(into: &model, runtime: runtime)
        if before != (model.selectedCategoryIndex, model.selectedIndex) {
            publishModel()
        }
    }

    /// The row keys, which act only while the item panel shows.
    private func routeItemKey(_ event: MenuInputEvent) {
        switch event {
        case .button(.accept):
            activateSelection()
        case .button(.xButton):
            requestDrop()
        case .button(.yButton):
            toggleFavouriteSelection()
        case .button(.leftEquip):
            perform { itemActions.useInLeftHand($0.item) }
        default:
            return
        }
    }

    /// True with no movie, whose row list is always shown.
    private var showsItems: Bool {
        guard let runtime = movie.loadedRenderer?.swfRuntime else { return true }
        return InventoryMenuMovieBridge.showsItems(runtime: runtime)
    }

    /// The movie moves its own focus and lists. With no movie, left and right
    /// change category here.
    private func move(_ direction: MenuInputEvent.Direction) {
        if let renderer = movie.loadedRenderer {
            driveMovie(direction, renderer: renderer)
            return
        }
        switch direction {
        case .left, .right:
            model.moveCategory(by: direction == .right ? 1 : -1)
            publishModel()
        case .up, .down:
            model.moveSelection(by: direction == .down ? 1 : -1)
            publishModel()
        }
    }

    /// A key the movie declines, such as right on the open rows, does nothing.
    private func driveMovie(_ direction: MenuInputEvent.Direction, renderer: any RendererPort) {
        guard let runtime = renderer.swfRuntime else { return }
        do {
            let moved = try InventoryMenuMovieBridge.navigate(
                direction, model: &model, runtime: runtime
            ) { try InventoryMenuMovieBridge.send($0, renderer: renderer) }
            if moved {
                publishModel()
            }
        } catch {
            movie.record(error)
        }
    }

    // MARK: - Actions

    private func apply(_ action: InventoryMenuAction) {
        switch action {
        case .close:
            close()
        case .equipSelected:
            adoptMovieSelection()
            activateSelection()
        case let .drop(count):
            movieAnsweredDrop = true
            movieQuantityOpen = false
            dropSelection(count: Int32(clamping: count))
        case let .quantitySlider(open):
            movieAnsweredDrop = movieAnsweredDrop || open
            movieQuantityOpen = open
        case let .item3D(visible):
            itemPreview.movieShowsItem = visible
        case let .itemHeld(held):
            itemPreview.presenter.preview.isHeld = held
        case let .zoomStep(step):
            itemPreview.zoom(wheelStep: step, movie: movie)
        case .showSoulGems:
            showSoulGems()
        case let .chooseCardListEntry(index):
            chooseSoulGem(index)
        }
    }

    // MARK: - Readout

    var snapshot: InventoryMenuControlSnapshot {
        var snapshot = InventoryMenuControlSnapshot(
            entryLines: model.entries.map(\.readoutLine),
            selectedIndex: model.selectedIndex
        )
        snapshot.preview = itemPreview.presenter.readout
        return snapshot
    }

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "InventoryMenu"
    )
}
