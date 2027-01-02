// The inventory menu's favourites, hotkeys, quantity slider, item card, and 3D
// item. R drops and Space marks a favourite, because the menu has no F binding.
// See docs/skyrim/ui/inventory-menu.md.

import Foundation
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagic
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import OpenSkySessionInterface

extension InventoryMenuController {
    // MARK: - Favourites and hotkeys

    func toggleFavouriteSelection() {
        perform {
            itemActions.refusal(.favourite, of: $0.item)
                ?? game.inventory.favouriteItems.toggleFavourite($0.item).text
        }
    }

    /// A number key in play: equips or unequips the bound item, or uses a potion,
    /// food, ingredient, or poison, as activating its row would.
    func useHotkey(_ slot: Int) {
        switch game.inventory.favouriteItems.hotkeyItem(slot) {
        case let .failure(outcome):
            lastActionText = outcome.text
        case let .success(item):
            let line = itemActions.useLine(item, .hotkey)
            lastActionText = line.text
            // A refusal shows its own notice, and a key that does nothing shows none.
            if line.isRefusal || line.text.isEmpty {
                return
            }
        }
        game.hud.showNotification(lastActionText ?? "")
        if isOpen {
            refreshModel()
        }
    }

    // MARK: - Quantity

    /// R: a stack of more than five asks how many first. The movie's `DropItem`
    /// opens its own quantity slider; without a movie the engine asks.
    func requestDrop() {
        guard let entry = model.selectedEntry else {
            lastActionText = "No row selected."
            return
        }
        if requestMovieDrop() {
            return
        }
        guard
            let prompt = InventoryQuantityPrompt.asking(
                item: entry.item, name: entry.name, count: entry.count
            )
        else {
            dropSelection()
            return
        }
        model.quantity = prompt
        lastActionText = prompt.text
    }

    /// True when the movie took the drop: it dropped one or opened its slider.
    private func requestMovieDrop() -> Bool {
        movieAnsweredDrop = false
        var called = false
        movie.publish { called = InventoryMenuMovieBridge.requestDrop(runtime: $0) }
        return called && movieAnsweredDrop
    }

    /// Keys for the movie's slider: left and right move it, accept drops, cancel keeps all.
    func routeMovieQuantity(_ event: MenuInputEvent) {
        guard let renderer = movie.loadedRenderer else {
            movieQuantityOpen = false
            return
        }
        do {
            try ItemCardSubMenuBridge.send(event, renderer: renderer)
        } catch {
            movie.record(error)
            movieQuantityOpen = false
        }
    }

    /// Left and right move by one, up and down by ten; accept drops, cancel keeps all.
    func routeQuantity(_ event: MenuInputEvent) {
        switch event {
        case .button(.accept), .button(.xButton):
            let count = model.quantity?.value ?? 1
            model.quantity = nil
            dropSelection(count: count)
        case .button(.cancel):
            model.quantity = nil
            lastActionText = "Dropped nothing."
        case let .move(direction):
            let step: Int32 = switch direction {
            case .left: -1
            case .right: 1
            case .down: -10
            case .up: 10
            }
            model.quantity?.adjust(by: step)
            lastActionText = model.quantity?.text
        case .button(.yButton), .button(.leftEquip), .button(.equip), .pointer, .release, .activate:
            return
        }
    }
}

/// The 3D item beside the list: how the player turns and zooms it, and its frame.
/// See docs/skyrim/ui/item-preview.md.
extension InventoryMenuController {
    func lookStick(_ stick: SIMD2<Float>) {
        guard isOpen, !isUnderBook else { return }
        itemPreview.lookStick(stick)
    }

    /// Each frame while the menu is open: steps the movie, so its slides and fades
    /// run, and shows the selected row's model.
    func tick(now: Double) {
        guard isOpen, !isUnderBook else { return }
        movie.advance(now: now)
        guard previewEnabled, let renderer = game.renderer else { return }
        itemPreview.tick(
            now: now,
            model: ItemPreviewReads.model(of: model.selectedEntry?.item, in: game.inventory),
            movie: movie, renderer: renderer, reportsTurns: true
        )
    }

    func switchZoom() {
        guard isOpen else { return }
        itemPreview.switchZoom(movie: movie)
    }

    /// The wheel goes to the movie, which scrolls a list or asks for a zoom step.
    func scroll(steps: Float) {
        guard isOpen, itemPreview.turnWheel(steps: steps, movie: movie) else { return }
        adoptMovieSelection()
    }

    /// The row keys, which act only while the item panel shows.
    func routeItemKey(_ event: MenuInputEvent) {
        switch event {
        case .button(.accept):
            activateSelection()
        case .button(.xButton):
            requestDrop()
        case .button(.yButton):
            toggleFavouriteSelection()
        case .button(.leftEquip):
            activateSelection(.leftAttack)
        case .button(.equip):
            activateSelection(.rightAttack)
        default:
            return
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
}

extension InventoryPort {
    /// Whether an item needs both hands.
    var takesBothHands: (FormID) -> Bool {
        { [equipment] item in equipment?.occupancy(of: item).hands == .bothHands }
    }
}
