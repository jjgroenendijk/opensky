// Both owners' tabs in the one category list, and the barter movie's raw deal question.
// The movie reads the side from the divider: a selected tab before it is the container's
// or the merchant's. See docs/skyrim/items/barter.md.

import Foundation
public import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface

nonisolated extension ContainerMenuMovieBridge {
    /// `ItemMenu.iSelectedCategory`, which the movies compare with the divider's index.
    public static let selectedCategoryName = "iSelectedCategory"
    /// The movie's own answer to its quantity slider, which decides whether to ask.
    public static let quantitySelectMethod = "onQuantityMenuSelect"

    /// The container's tabs, the divider, then the player's tabs. Each tab keeps a `flag`
    /// of its own, because a flag of 0 is a divider.
    public static func categoryRows(_ model: ContainerMenuModel) -> [[String: AS2Value]] {
        let container = InventoryMenuMovieBridge.categoryRows(model.container)
        var divider: [String: AS2Value] = [:]
        divider["text"] = .string("")
        divider["index"] = .integer(container.count)
        divider["flag"] = .integer(0)
        divider["divider"] = .boolean(true)
        divider["bDontHide"] = .boolean(true)
        divider["savedItemIndex"] = .integer(0)
        let first = container.count + 1
        let player = InventoryMenuMovieBridge.categoryRows(model.player).enumerated()
            .map { offset, row in
                var moved = row
                moved["index"] = .integer(first + offset)
                moved["flag"] = .integer(InventoryMenuModel.categoryFlag(first + offset))
                return moved
            }
        return container + [divider] + player
    }

    /// Selects the active side's tab, in the list and on the menu itself.
    static func selectCategory(of model: ContainerMenuModel, runtime: SWFMovieRuntime) {
        let index = model.selectedTab
        InventoryMenuMovieBridge.select(
            index, count: categoryRows(model).count, atPath: categoryListPath, runtime: runtime
        )
        InventoryMenuMovieBridge.centre(index, atPath: categoryListPath, runtime: runtime)
        runtime.node(atPath: menuPath, from: runtime.root)?.object
            .assign(.integer(index), for: selectedCategoryName)
    }

    /// Sends one arrow key to the movie, which owns the focus, the category list, and with it
    /// the side: up and down move the focused list, left closes the item panel, and right
    /// opens it. The model then takes the tab or row the movie selected. False when the
    /// movie declined the key.
    public static func navigate(
        _ direction: MenuInputEvent.Direction,
        model: inout ContainerMenuModel,
        runtime: SWFMovieRuntime,
        deliver: (MenuInputEvent) throws -> Bool
    ) rethrows -> Bool {
        guard try deliver(.move(direction)) else { return false }
        adoptSelection(into: &model, runtime: runtime)
        return true
    }

    /// Takes the tab or the row that a key, the cursor, or the wheel selected in the movie.
    /// A new tab has other rows, so the movie's row index belongs to the old ones. True when
    /// the selection changed.
    @discardableResult
    public static func adoptSelection(
        into model: inout ContainerMenuModel, runtime: SWFMovieRuntime
    ) -> Bool {
        let before = (model.selectedTab, model.active.selectedIndex)
        let tab = InventoryMenuMovieBridge.selectedIndex(
            runtime: runtime, atPath: categoryListPath
        )
        if let tab, tab != model.selectedTab {
            model.selectTab(tab)
        } else if let row = selectedIndex(runtime: runtime) {
            model.select(row)
        }
        return before != (model.selectedTab, model.active.selectedIndex)
    }

    /// Answers `GetRawDealWarningString`: the movie passes the transaction value, and the
    /// second number is the merchant's gold the movie holds.
    static func rawDealText(
        arguments: [AS2Value], texts: TradeTexts, runtime: SWFMovieRuntime
    ) -> String {
        let menu = runtime.node(atPath: menuPath, from: runtime.root)
        let gold = menu?.object.lookup(vendorGoldName)?.property.value
        return texts.merchantShortText(
            price: Int64(number(arguments.first)), gold: Int32(clamping: number(gold))
        )
    }

    private static func number(_ value: AS2Value?) -> Int {
        guard case let .number(number)? = value, number.isFinite else { return 0 }
        return Int(max(-1e15, min(1e15, number)))
    }

    /// Gives the barter movie an amount as its slider does. It asks its raw deal question
    /// when the sale is worth more than the merchant's gold, and else trades at once.
    public static func offer(count: Int, runtime: SWFMovieRuntime) {
        let event = runtime.runtime.makeObject()
        event.assign(.integer(count), for: "amount")
        runtime.callMovie(
            quantitySelectMethod, atPath: menuPath, arguments: [.object(event)]
        )
    }
}
