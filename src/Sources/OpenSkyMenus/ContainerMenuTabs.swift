// The tabs of the container and barter menus, one block per owner with a divider between
// them. See docs/skyrim/ui/inventory-menu.md#item-kinds-and-tabs.

import Foundation
public import OpenSkyGameData

/// The tab block of each owner. The first tab of a block shows every item.
nonisolated public struct ContainerMenuTabs: Equatable, Sendable {
    public let container: [InventoryMenuCategory]
    public let player: [InventoryMenuCategory]

    /// Two whole blocks whose first tab reads "All".
    public static let vanilla = ContainerMenuTabs(
        container: InventoryMenuCategory.engineOrder, player: InventoryMenuCategory.engineOrder
    )

    private init(container: [InventoryMenuCategory], player: [InventoryMenuCategory]) {
        self.container = container
        self.player = player
    }

    /// Each block's first tab carries its owner's name. A plain container has only that tab;
    /// a merchant and a follower have the whole block.
    public init(
        texts: InventoryMenuTexts, containerName: String, playerName: String,
        showsWholeContainerBlock: Bool
    ) {
        func block(named name: String) -> [InventoryMenuCategory] {
            [InventoryMenuCategory(label: name, families: [])]
                + InventoryMenuCategory.tabs(texts: texts).dropFirst()
        }
        let container = block(named: containerName)
        self.init(
            container: showsWholeContainerBlock ? container : Array(container.prefix(1)),
            player: block(named: playerName)
        )
    }
}

nonisolated extension ContainerMenuModel {
    /// Where the active side's selected tab sits in the one category list, which holds the
    /// container's tabs, the divider, and the player's tabs.
    public var selectedTab: Int {
        let selected = active.selectedCategoryIndex
        return side == .container ? selected : container.categories.count + 1 + selected
    }

    /// Shows the tab at `index` of that list, and with it its owner's side. The divider and
    /// an index past the end change nothing.
    public mutating func selectTab(_ index: Int) {
        let divider = container.categories.count
        if container.categories.indices.contains(index) {
            select(side: .container)
            container.selectCategory(index)
        } else if player.categories.indices.contains(index - divider - 1) {
            select(side: .player)
            player.selectCategory(index - divider - 1)
        }
    }
}
