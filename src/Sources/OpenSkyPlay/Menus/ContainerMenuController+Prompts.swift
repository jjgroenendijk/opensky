// The container and barter menu's two prompts: the count slider for a stack of more
// than five, and the confirm a sale opens when the merchant has too little gold
// (`sNotEnoughVendorGold`). A live movie draws both on its item card; without one
// the engine asks. See docs/skyrim/items/barter.md.

import OpenSkyMenus
import OpenSkyMenusInterface

extension ContainerMenuController {
    func route(_ event: MenuPointerEvent) {
        ContainerMenuMouse(owner: self).route(event)
    }

    /// Opens the movie's quantity slider at `count`. False without a movie.
    func showMovieQuantity(_ count: Int32) -> Bool {
        movie.publish { ItemCardSubMenuBridge.showQuantity(maximum: Int(count), runtime: $0) }
        return movieSubMenuOpen
    }

    /// Hands the barter movie a sale the merchant cannot pay, so the movie asks its own
    /// raw deal question. False without a movie.
    func showMovieRawDeal(count: Int32) -> Bool {
        movie.publish { ContainerMenuMovieBridge.offer(count: Int(count), runtime: $0) }
        return movieSubMenuOpen
    }

    /// The movie's answer: the slider's amount, or a confirmed sale. The barter movie has
    /// asked its raw deal question by now, so a sale takes the gold the merchant has.
    func transferFromMovie(count: Int32) {
        movieSubMenuOpen = false
        if ContainerMenuReading(owner: self).takesTransfer() {
            return
        }
        if let sale = pendingSale {
            pendingSale = nil
            move(sale.entry, count: sale.count, acceptingLess: true)
            return
        }
        guard let entry = model.selectedEntry else { return }
        move(entry, count: count, acceptingLess: mode == .barter)
    }

    /// Keys for the movie's slider or confirm message. Cancel keeps the item.
    func routeMovieSubMenu(_ event: MenuInputEvent) {
        if event == .button(.cancel) {
            readsNextTransfer = false
        }
        if event == .button(.cancel), let sale = pendingSale {
            pendingSale = nil
            noteAction("Kept \(sale.entry.name).")
        }
        guard let renderer = movie.loadedRenderer else {
            movieSubMenuOpen = false
            return
        }
        do {
            try ItemCardSubMenuBridge.send(event, renderer: renderer)
        } catch {
            movie.record(error)
            movieSubMenuOpen = false
        }
    }

    /// Left and right move by one, up and down by ten. Accept moves the count or
    /// takes the merchant's gold; cancel moves nothing.
    func routePrompt(_ event: MenuInputEvent) {
        if let sale = pendingSale {
            routeSaleConfirm(event, sale: sale)
        } else {
            routeQuantity(event)
        }
    }

    private func routeSaleConfirm(
        _ event: MenuInputEvent, sale: (entry: InventoryMenuEntry, count: Int32)
    ) {
        switch event {
        case .button(.accept):
            pendingSale = nil
            move(sale.entry, count: sale.count, acceptingLess: true)
        case .button(.cancel):
            pendingSale = nil
            noteAction("Kept \(sale.entry.name).")
        default:
            return
        }
    }

    private func routeQuantity(_ event: MenuInputEvent) {
        switch event {
        case .button(.accept), .button(.xButton):
            guard let prompt = quantity else { return }
            quantity = nil
            guard let entry = model.selectedEntry, entry.item == prompt.item else {
                noteAction("The row changed; moved nothing.")
                return
            }
            if ContainerMenuReading(owner: self).takesTransfer() {
                return
            }
            move(entry, count: prompt.value)
        case .button(.cancel):
            quantity = nil
            readsNextTransfer = false
            noteAction("Moved nothing.")
        case let .move(direction):
            let step: Int32 = switch direction {
            case .left: -1
            case .right: 1
            case .down: -10
            case .up: 10
            }
            quantity?.adjust(by: step)
            if let text = quantity?.text {
                noteAction(text)
            }
        case .button(.yButton), .button(.leftEquip), .button(.equip), .pointer, .release, .activate:
            return
        }
    }
}
