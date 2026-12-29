// The container menu's item keys and its cursor, and reading a book from it. The menu stays
// open under the book. See docs/skyrim/ui/books.md#from-a-menu.

import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import OpenSkySessionInterface

/// What the item keys do with the selected row, books included.
@MainActor
struct ContainerMenuReading {
    let owner: ContainerMenuController

    /// The menu is open but not drawn while a book shows.
    var isUnderBook: Bool {
        owner.game.menuMode.stack.contains(BookMenuCoordinator.identifier)
    }

    /// Advances the movie and the item model. Both stand still under a book.
    func tick(now: Double) {
        guard owner.isOpen, !isUnderBook else { return }
        owner.movie.advance(now: now)
        guard let renderer = owner.game.renderer else { return }
        owner.itemPreview.tick(
            now: now,
            model: ItemPreviewReads.model(
                of: owner.model.selectedEntry?.item, in: owner.game.inventory
            ),
            movie: owner.movie, renderer: renderer
        )
    }

    private var side: ContainerMenuModel.Side {
        owner.model.side
    }

    /// The selected row when it is a book this menu can open. A barter cannot read.
    private var book: InventoryMenuEntry? {
        guard
            owner.mode == .container, let entry = owner.model.selectedEntry,
            owner.books().isBook(entry.item)
        else { return nil }
        return entry
    }

    func press(_ button: MenuInputEvent.Button) {
        switch button {
        case .accept:
            guard side == .container || !read() else { return }
            owner.activateSelection()
        case .equip, .leftEquip:
            read()
        case .xButton:
            storeOrTakeAll()
        case .yButton, .cancel:
            return
        }
    }

    /// Ready Weapon stores the player's row. On the container's side it takes all.
    private func storeOrTakeAll() {
        guard owner.mode == .container else { return }
        if side == .player {
            owner.activateSelection()
        } else {
            takeAll()
        }
    }

    /// Moves everything and closes the menu. A follower's trade and a pocket have no Take
    /// All (docs/skyrim/items/barter.md#take-all).
    func takeAll() {
        guard
            owner.mode == .container, owner.pickpocketTarget == nil, owner.teammateTarget == nil
        else { return }
        guard owner.game.inventory.runtime != nil, let container = owner.container else {
            owner.note(InventoryCore.noRuntimeText)
            return
        }
        owner.note(owner.deals.takeAll(from: container))
        owner.close()
    }

    /// The movie's `EquipItem`.
    func readOrEquip() {
        guard let entry = owner.model.selectedEntry, !read() else { return }
        owner.note(owner.deals.toggleEquip(entry))
        owner.refreshModel()
    }

    /// Opens the selected book. A stack of more than five in the container opens the slider
    /// first, when it has weight. False when the row is no book.
    @discardableResult
    func read() -> Bool {
        guard let entry = book else { return false }
        if
            side == .container, !owner.model.takesWholeStack,
            let prompt = InventoryQuantityPrompt.asking(
                item: entry.item, name: entry.name, count: entry.count, verb: "Read"
            )
        {
            owner.readsNextTransfer = true
            if !owner.showMovieQuantity(prompt.maximum) {
                owner.quantity = prompt
                owner.note(prompt.text)
            }
            return true
        }
        open(entry)
        return true
    }

    /// True when the amount or transfer that just came belongs to a book. It opens one
    /// book, whatever the amount is.
    func takesTransfer() -> Bool {
        guard owner.readsNextTransfer else { return false }
        owner.readsNextTransfer = false
        guard let entry = book else { return false }
        open(entry)
        return true
    }

    /// A spell tome teaches from the list and leaves the side in view.
    private func open(_ entry: InventoryMenuEntry) {
        let books = owner.books()
        let holder = side == .container ? owner.container ?? .player : .player
        if books.readTome(entry.item, from: holder) {
            owner.refreshModel()
            return
        }
        let start = owner.itemPreview.presenter.glideStart
        owner.itemPreview.putAway(renderer: owner.game.renderer)
        books.open(item: entry.item, takeOffer: nil, copy: entry.copy, start: start)
    }

    /// Runs a mouse button's `send` to the movie. With Shift held, the take it asks for on
    /// the container's side reads the book instead.
    func pressing(_ event: MenuPointerEvent, send: () -> Void) {
        let reads = event.isShiftHeld && event.phase == .pressed && !owner.movieSubMenuOpen
            && side == .container && book != nil
        if reads {
            owner.readsNextTransfer = true
        }
        send()
        if reads, !owner.movieSubMenuOpen {
            owner.readsNextTransfer = false
        }
    }
}

/// The cursor and the wheel over the container and barter movies.
@MainActor
struct ContainerMenuMouse {
    let owner: ContainerMenuController

    /// The movie selects on hover, acts on a press, and holds the item.
    func route(_ event: MenuPointerEvent) {
        guard owner.isOpen, !owner.itemPreview.isZooming else { return }
        guard owner.movie.isLoaded else {
            if event.phase == .pressed {
                owner.route(.button(event.isShiftHeld ? .equip : .accept))
            }
            return
        }
        ContainerMenuReading(owner: owner).pressing(event) {
            owner.movie.publish { TitleMenuMovieBridge.handle(event, runtime: $0) }
        }
        adoptSelection()
    }

    /// The movie scrolls a list or asks for a zoom step.
    func scroll(steps: Float) {
        guard
            owner.isOpen, owner.itemPreview.turnWheel(steps: steps, movie: owner.movie)
        else { return }
        adoptSelection()
    }

    private func adoptSelection() {
        guard owner.isOpen, let runtime = owner.movie.loadedRenderer?.swfRuntime else { return }
        if ContainerMenuMovieBridge.adoptSelection(into: &owner.model, runtime: runtime) {
            owner.publishModel()
        }
    }
}
