// The container and barter menus: two vanilla movies over one two-pane list.
// The list is `ContainerMenuModel`, the movies are `ContainerMenuMovieBridge`,
// and every transaction is an `InventoryCoordinator` call.
// See docs/skyrim/items/barter.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface

/// What `ContainerMenuController` reads from the session. `GameViewController` conforms.
@MainActor
protocol ContainerMenuHost: MenuInputConsumer, SendableMetatype {
    var worldState: any WorldStateStorePort { get }
    var streamer: any CellStreamerPort { get }
    var mapWorld: any MapWorldPort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var menuMode: any MenuModePort { get }
    var ragdoll: any RagdollPort { get }
    var renderer: (any RendererPort)? { get }
    var swfMovies: any SWFMovieSourcePort { get }
}

/// Holds the container menu's target, list and movie state for `game`.
final class ContainerMenuController {
    static let containerIdentifier = MenuIdentifier.containerMenu
    static let barterIdentifier = MenuIdentifier.barterMenu
    /// Frames the movie's fade needs to settle, the same as `inventorymenu.swf`.
    static let activationTicks = 20

    unowned let game: any ContainerMenuHost
    private(set) var isOpen = false
    private(set) var mode = ContainerMenuModel.Mode.container
    var model = ContainerMenuModel.empty
    /// Nominated for barter, or taken from the crosshair for a container.
    private(set) var container: InventoryHolder?
    private(set) var containerName: String?
    /// Nil for a nominated or looted container, which trades anything.
    private(set) var vendor: Vendor?
    /// The actor the player barters with, whom the price perks name.
    private(set) var merchant: ReferenceKey?
    /// A chest vendor's own inventory; its unworn items and gold join the vendor's side.
    var vendorOwnStock: InventoryHolder?
    /// The barter partner has no vendor faction now, so its side of the menu stays empty.
    var hidesVendorSide = false
    /// The living actor whose pockets are open. Each take then rolls the chance.
    var pickpocketTarget: ReferenceKey?
    /// The follower whose own items are open, which keeps its outfit and carry weight.
    var teammateTarget: ReferenceKey?
    /// The placed container the menu shows, whose close sound plays when it closes.
    var containerInteraction: PlacedInteraction?
    /// Whether a take from the open pockets succeeded, so "Pockets Picked" counts once.
    var pickedOpenPockets = false
    /// The count slider a stack of more than five opens before it moves.
    var quantity: InventoryQuantityPrompt?
    /// A sale the merchant cannot pay in full, waiting for accept or cancel.
    var pendingSale: (entry: InventoryMenuEntry, count: Int32)?
    /// The next amount or transfer the movie sends opens the selected book instead.
    var readsNextTransfer = false
    /// The movie's item card shows its slider or its question, so keys go to the movie.
    var movieSubMenuOpen = false
    /// On by default, so play mode draws the menu. The HUD is suspended while
    /// the movie holds the single SWF layer.
    private(set) var movieEnabled = true
    let movie: MenuMovieSession
    /// The 3D item beside the list. See docs/skyrim/ui/item-preview.md.
    let itemPreview: ItemPreviewControls

    var deals: ContainerMenuDeals {
        ContainerMenuDeals(game: game)
    }

    /// The player's own damage and armour, for the card.
    let shownGearStats: () -> ShownGearStats
    fileprivate let readiedScrolls: () -> Set<FormID>
    /// Reads the player's numbers for the bar.
    fileprivate let readBar: () -> ItemMenuBar
    fileprivate var bar = ItemMenuBar()
    /// The player's name, for the first tab of the player's block.
    fileprivate let playerName: () -> String
    /// Whether a copy with this owner and value in this container shows its name in red.
    fileprivate let marksTheft: (ItemOwner?, Int32, ReferenceKey) -> Bool

    let books: () -> any BookMenuPort

    init(
        game: any ContainerMenuHost, itemPreview: ItemPreviewControls,
        books: @escaping () -> any BookMenuPort,
        playerName: @escaping () -> String,
        shownGearStats: @escaping () -> ShownGearStats,
        readiedScrolls: @escaping () -> Set<FormID>,
        bar: @escaping () -> ItemMenuBar,
        marksTheft: @escaping (ItemOwner?, Int32, ReferenceKey) -> Bool
    ) {
        self.game = game
        self.itemPreview = itemPreview
        self.books = books
        self.playerName = playerName
        self.shownGearStats = shownGearStats
        self.readiedScrolls = readiedScrolls
        readBar = bar
        self.marksTheft = marksTheft
        movie = MenuMovieSession(
            movies: game.swfMovies, hud: game.hud, label: "container menu movie",
            logger: ContainerMenuLog.logger
        ) { [unowned game] in game.renderer }
    }

    /// The two modes are two movies, so each has its own stack identifier.
    var activeIdentifier: MenuIdentifier {
        mode == .barter ? Self.barterIdentifier : Self.containerIdentifier
    }

    // MARK: - Lifecycle

    /// Opens on the nominated container, else on the crosshair's container,
    /// else on the nearest corpse.
    func open() {
        guard !isOpen else { return }
        guard ContainerMenuTarget(owner: self).resolveTarget() else {
            noteAction("No container selected. Look at one, or nominate a merchant.")
            return
        }
        isOpen = true
        // Each opening starts on the container's first tab.
        model = .empty
        itemPreview.menuOpened()
        if mode == .container, let container {
            game.inventory.containerTrade.visitBegan(on: container)
        }
        refreshModel()
        game.menuMode.inputConsumer = game
        game.menuMode.present(activeIdentifier)
        if movieEnabled {
            startMovie()
        }
        if let looted = lootedActor {
            game.ragdoll.containerMenu(on: looted, closing: false)
        }
    }

    /// The actor whose own items the container menu shows to loot: not a pickpocket, a
    /// follower's items, or a trade. The ragdoll decides whether it is dead.
    var lootedActor: ReferenceKey? {
        guard
            mode == .container, pickpocketTarget == nil, teammateTarget == nil,
            let container, case .actor = container.owner
        else { return nil }
        return container.key
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        quantity = nil
        pendingSale = nil
        readsNextTransfer = false
        movieSubMenuOpen = false
        game.menuMode.dismiss(activeIdentifier)
        movie.stop()
        itemPreview.menuClosed(renderer: game.renderer)
        game.inventory.containerTrade.visitEnded()
        if let containerInteraction {
            game.inventory.containerTrade.menuClosed(on: containerInteraction)
        }
        if let looted = lootedActor {
            game.ragdoll.containerMenu(on: looted, closing: true)
        }
        game.dialogueMenu.menuAboveClosed()
    }

    /// An open menu closes and reopens, so the stack identifier matches.
    func setMode(_ newMode: ContainerMenuModel.Mode) {
        guard newMode != mode else { return }
        let wasOpen = isOpen
        close()
        mode = newMode
        if wasOpen {
            open()
        }
    }

    /// Binds the menu to `holder`. `vendor` is nil for a plain container.
    func target(
        _ holder: InventoryHolder,
        name: String,
        vendor: Vendor? = nil,
        merchant: ReferenceKey? = nil
    ) {
        container = holder
        containerInteraction = nil
        pickpocketTarget = nil
        teammateTarget = nil
        pickedOpenPockets = false
        containerName = name
        self.vendor = vendor
        self.merchant = merchant
        vendorOwnStock = nil
        hidesVendorSide = false
    }

    /// The vanilla menus show no action line, so the outcome goes to the log.
    func noteAction(_ text: String) {
        ContainerMenuLog.note(text)
    }

    /// Re-reads both inventories. Every transaction calls this, so the list and
    /// the movie cannot drift.
    func refreshModel() {
        ContainerMenuTransfers(owner: self).refreshModel()
    }

    func switchSide() {
        model.switchSide()
        refreshModel()
    }

    /// The rows, and the selected row's card: the movie fades the card in with the
    /// panel and asks for its item, so a card left empty reads "undefined".
    func publishModel() {
        let model = model
        let cards = game.inventory.itemCards
        let stats = shownGearStats()
        var card = InventoryMenuMovieBridge.card(for: model.selectedEntry, stats: stats) {
            cards.itemCard(for: $0)
        }
        let numbers = GearNumbers(items: game.inventory.itemDefinitions, stats: stats)
        card = bar.comparing(
            card, with: model.selectedEntry, isOwn: model.side == .player, numbers: numbers
        )
        card?.pickpocketChance = deals.shownChance(model, of: pickpocketTarget, in: container)
        let (shown, bar) = (card, bar)
        movie.publish {
            ContainerMenuMovieBridge.publish(model, runtime: $0)
            InventoryMenuMovieBridge.publishItemCard(shown, runtime: $0)
            bar.publish(for: model, runtime: $0)
        }
    }

    // MARK: - Movie

    /// Brings the mode's vanilla movie up in place of the gameplay HUD.
    private func startMovie() {
        let mode = mode
        let tradeTexts = game.inventory.containerTrade.tradeTexts
        movie.start(MenuMovie(
            path: ContainerMenuMovieBridge.moviePath(for: mode),
            activationTicks: Self.activationTicks,
            prepare: ContainerMenuMovieBridge.prepare(runtime:),
            activate: { [weak self] runtime in
                ContainerMenuMovieBridge.activate(
                    runtime: runtime, mode: mode, tradeTexts: tradeTexts
                ) { [weak self] in
                    self?.apply($0)
                }
            },
            didLoad: { [weak self] in
                // The panel opens on the rows, and the item card with it; it moves the
                // selection, so the rows are written again after it.
                self?.publishModel()
                self?.movie.publish { ItemCardSubMenuBridge.showItemsList(runtime: $0) }
                self?.publishModel()
            }
        ))
    }

    // MARK: - Input

    func route(_ event: MenuInputEvent) {
        guard isOpen else { return }
        if case let .pointer(right, down) = event {
            itemPreview.drag(right: right, down: down)
            return
        }
        guard !itemPreview.zoomTakes(event, movie: movie) else { return }
        if movieSubMenuOpen {
            routeMovieSubMenu(event)
            return
        }
        if quantity != nil || pendingSale != nil {
            routePrompt(event)
            return
        }
        switch event {
        case .button(.accept) where !showsItems:
            move(.right)
        case .button(.cancel):
            close()
        case let .button(button):
            guard showsItems else { return }
            ContainerMenuReading(owner: self).press(button)
        case .pointer, .release, .activate:
            return
        case let .move(direction):
            move(direction)
        }
    }

    /// True with no movie, whose row list is always shown.
    private var showsItems: Bool {
        guard let runtime = movie.loadedRenderer?.swfRuntime else { return true }
        return InventoryMenuMovieBridge.showsItems(runtime: runtime)
    }

    /// The movie moves its own focus, category list, and side. With no movie, left and
    /// right swap sides here.
    private func move(_ direction: MenuInputEvent.Direction) {
        if let renderer = movie.loadedRenderer {
            driveMovie(direction, renderer: renderer)
            return
        }
        switch direction {
        case .left, .right:
            switchSide()
        case .up, .down:
            model.moveSelection(by: direction == .down ? 1 : -1)
            publishModel()
        }
    }

    /// A key the movie declines, such as right on the open rows, does nothing.
    private func driveMovie(_ direction: MenuInputEvent.Direction, renderer: any RendererPort) {
        guard let runtime = renderer.swfRuntime else { return }
        do {
            let moved = try ContainerMenuMovieBridge.navigate(
                direction, model: &model, runtime: runtime
            ) { try ContainerMenuMovieBridge.send($0, renderer: renderer) }
            if moved {
                publishModel()
            }
        } catch {
            movie.record(error)
        }
    }
}

/// The container menu's log, which takes the outcome lines the vanilla menus do not show.
enum ContainerMenuLog {
    static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "ContainerMenu"
    )

    static func note(_ text: String) {
        logger.info("\(text, privacy: .public)")
    }
}

extension ContainerMenuController {
    private func apply(_ action: ContainerMenuAction) {
        switch action {
        case .close:
            close()
        case let .transfer(count):
            transferFromMovie(count: Int32(clamping: count))
        case .takeAll:
            ContainerMenuReading(owner: self).takeAll()
        case .equipSelected:
            ContainerMenuReading(owner: self).readOrEquip()
        case let .subMenu(open):
            movieSubMenuOpen = open
        case let .item3D(visible):
            itemPreview.movieShowsItem = visible
        case let .itemHeld(held):
            itemPreview.presenter.preview.isHeld = held
        case let .zoomStep(step):
            itemPreview.zoom(wheelStep: step, movie: movie)
        }
    }

    func tick(now: Double) {
        ContainerMenuReading(owner: self).tick(now: now)
    }

    func lookStick(_ stick: SIMD2<Float>) {
        guard isOpen, !ContainerMenuReading(owner: self).isUnderBook else { return }
        itemPreview.lookStick(stick)
    }

    func switchZoom() {
        guard isOpen else { return }
        itemPreview.switchZoom(movie: movie)
    }
}

/// Finds what the container menu opens on: the searched target, else the nearest corpse.
@MainActor
struct ContainerMenuTarget {
    let owner: ContainerMenuController

    func resolveTarget() -> Bool {
        if owner.container != nil {
            return true
        }
        if
            let interaction = owner.game.hud.interactionTarget?.interaction,
            interaction.action == .search
        {
            return owner.nominate(interaction)
        }
        return owner.game.ragdoll.searchNearestCorpse()
    }
}

/// Moves items, picks pockets, and refreshes the menu model of a `ContainerMenuController`.
struct ContainerMenuTransfers {
    let owner: ContainerMenuController
}

extension ContainerMenuTransfers {
    /// Re-reads both inventories. Every transaction calls this, so the list and
    /// the movie cannot drift.
    func refreshModel() {
        guard
            let inventory = owner.game.inventory.runtime?.inventory,
            let container = owner.container
        else {
            owner.model = .empty
            return
        }
        let cards = owner.game.inventory.itemCards
        let naming: InventoryCopyNaming = { cards.shownName(of: $0, copy: $1) }
        let name = owner.containerName ?? "Container"
        var refreshed = ContainerMenuModel.build(
            container: (container, name),
            mode: owner.mode,
            pricing: owner.game.inventory.containerTrade.barterPricing(with: owner.merchant),
            runtime: inventory,
            tabs: ContainerMenuTabs(
                texts: cards.menuTexts, containerName: name,
                playerName: owner.playerName(),
                showsWholeContainerBlock: owner.mode == .barter || owner.teammateTarget != nil
            ),
            naming: naming
        )
        if let own = owner.vendorOwnStock {
            let ownModel = InventoryMenuModel.build(
                holder: own, runtime: inventory,
                categories: InventoryMenuCategory.tabs(texts: cards.menuTexts), naming: naming
            )
            refreshed.container = refreshed.container.adding(ownModel.unworn)
        }
        refreshed.player.markHands(
            scrolls: owner.readiedScrolls(), twoHanded: owner.game.inventory.takesBothHands
        )
        refreshed.player.carriedWeight = owner.game.inventory.armourWeights.playerCarriedWeight
        if owner.mode == .barter {
            refreshed.player.hide(owner.game.inventory.scriptItems.questItems)
        }
        if owner.teammateTarget != nil {
            refreshed.container = refreshed.container
                .hiding(owner.game.inventory.teammateTrades.teammateOutfit(of: container))
        }
        if owner.hidesVendorSide {
            refreshed.clearContainerRows()
        }
        let souls = owner.game.inventory.itemCards.menuTexts.souls
        refreshed.container.soulTexts = souls
        refreshed.player.soulTexts = souls
        if let items = owner.game.inventory.itemDefinitions {
            refreshed.markBestInClass(BestInClass(items: items, stats: owner.shownGearStats()))
        }
        if owner.mode == .container {
            let death = owner.game.worldState.component(ActorDeathState.self, for: container.key)
            let neverMarks = owner.teammateTarget != nil || death?.isDead == true
            refreshed.markTheft { entry in
                !neverMarks && owner.marksTheft(entry.copy?.owner, entry.value, container.key)
            }
        }
        refreshed.restore(from: owner.model)
        owner.model = refreshed
        owner.bar = owner.readBar()
        owner.publishModel()
    }

    /// Moves `count` of `entry`. A sale the merchant cannot pay waits for a confirm.
    func move(_ entry: InventoryMenuEntry, count: Int32, acceptingLess: Bool = false) {
        guard owner.game.inventory.runtime != nil, let container = owner.container else {
            owner.note(InventoryCore.noRuntimeText)
            return
        }
        if owner.pickpocketTarget != nil, owner.mode == .container {
            pickpocket(entry, count: count, from: container)
            return
        }
        let transfer: ContainerTransfer = switch (owner.mode, owner.model.side) {
        case (.container, .container): .take
        case (.container, .player): .store
        case (.barter, .container): .buy
        case (.barter, .player): .sell
        }
        let isTeammateTrade = owner.teammateTarget != nil
        if
            isTeammateTrade,
            let notice = owner.deals.teammateRefusal(
                transfer, entry.item, of: container, name: owner.containerName
            )
        {
            owner.note(notice)
            return
        }
        let count = isTeammateTrade && transfer == .store
            ? owner.game.inventory.teammateTrades
            .teammateRoom(for: entry.item, count: count, teammate: container) : count
        do {
            var deal = ContainerDeal(
                transfer: transfer, move: (entry, count), container: container,
                vendor: owner.vendor, merchant: owner.merchant
            )
            deal.ownStock = owner.vendorOwnStock
            let reply = try owner.deals.transfer(deal, acceptingLess: acceptingLess)
            if isTeammateTrade {
                owner.game.inventory.teammateTrades.redress(container, after: entry.item)
            }
            if reply.merchantShort {
                owner.pendingSale = (entry, count)
                if !owner.showMovieRawDeal(count: count) {
                    owner.note(
                        reply
                            .text + " Accept sells for the merchant's gold; cancel keeps the item."
                    )
                }
            } else {
                owner.note(reply.text)
            }
        } catch {
            owner.note("\(owner.model.transferLabel) refused: \(String(describing: error))")
        }
        refreshModel()
    }

    func pickpocket(
        _ entry: InventoryMenuEntry,
        count: Int32,
        from container: InventoryHolder
    ) {
        let outcome = owner.deals.pickpocket(
            entry,
            count: count,
            side: owner.model.side,
            target: container
        )
        owner.note(outcome.text)
        if outcome.result.took, !owner.pickedOpenPockets {
            owner.pickedOpenPockets = true
            owner.deals.notePocketsPicked()
        }
        if outcome.result.caught {
            owner.close()
        }
        owner.refreshModel()
    }
}
