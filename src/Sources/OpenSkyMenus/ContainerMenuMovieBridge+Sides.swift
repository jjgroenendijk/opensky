// Both owners' tabs in the one category list, and the barter movie's raw deal question.
// The movie reads the side from the divider: a selected tab before it is the container's
// or the merchant's. See docs/skyrim/items/barter.md.

import Foundation
public import OpenSkyFormatsSWF
import OpenSkyGameData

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

    /// Where the active side's selected tab sits in `categoryRows`.
    public static func categoryIndex(_ model: ContainerMenuModel) -> Int {
        let selected = model.active.selectedCategoryIndex
        return model.side == .container
            ? selected : model.container.categoryLabels.count + 1 + selected
    }

    /// Selects the active side's tab, in the list and on the menu itself.
    static func selectCategory(of model: ContainerMenuModel, runtime: SWFMovieRuntime) {
        let index = categoryIndex(model)
        InventoryMenuMovieBridge.select(
            index, count: categoryRows(model).count, atPath: categoryListPath, runtime: runtime
        )
        InventoryMenuMovieBridge.centre(index, atPath: categoryListPath, runtime: runtime)
        runtime.node(atPath: menuPath, from: runtime.root)?.object
            .assign(.integer(index), for: selectedCategoryName)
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
