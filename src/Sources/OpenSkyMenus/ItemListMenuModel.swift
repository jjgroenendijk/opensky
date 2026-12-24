// The rows of a list menu that is not the inventory: the magic menu's spells and the
// gift menu's items. Categories hold rows; the engine owns the selection.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface

nonisolated public struct ItemListRow: Equatable, Sendable {
    /// What the screen's world finds the row's thing by: an item's FormID, or a spell's
    /// position in the known list.
    public var tag: UInt32
    public var name: String
    public var count: Int32
    public var isEquipped: Bool
    /// The hands a readied spell holds; empty for any other row.
    public var hands: HandSlots
    /// The item card of a spell row; nil hides the card.
    public var spellCard: MagicMenuSpellCard?
    /// Drawn in the movie's warning colour, such as a harmful effect on the player.
    public var isNegative: Bool

    /// The gold value of one item; 0 for a row that is no item.
    public var value: Int32 = 0
    /// The copy an item row stands for; nil when every copy is alike.
    public var copy: ItemCopy?
    /// The menu display object of a spell or a shout, whose model the menu shows.
    public var displayObject: ResolvedFormID?

    public init(
        tag: UInt32, name: String, count: Int32 = 1, isEquipped: Bool = false,
        hands: HandSlots = [], spellCard: MagicMenuSpellCard? = nil, isNegative: Bool = false
    ) {
        self.tag = tag
        self.name = name
        self.count = count
        self.isEquipped = isEquipped
        self.hands = hands
        self.spellCard = spellCard
        self.isNegative = isNegative
    }

    /// The row as the text panel lists it.
    var line: String {
        let count = count > 1 ? " (\(count))" : ""
        return "\(name)\(count)\(isEquipped ? "  [equipped]" : "")"
    }
}

nonisolated public struct ItemListCategory: Equatable, Sendable {
    public var label: String
    public var rows: [ItemListRow]

    public init(label: String, rows: [ItemListRow]) {
        self.label = label
        self.rows = rows
    }
}

nonisolated struct ItemListMenuModel: Equatable, Sendable {
    private(set) var categories: [ItemListCategory]
    private(set) var selectedCategory = 0
    private(set) var selectedRow = 0

    var rows: [ItemListRow] {
        categories.indices.contains(selectedCategory) ? categories[selectedCategory].rows : []
    }

    var selected: ItemListRow? {
        rows.indices.contains(selectedRow) ? rows[selectedRow] : nil
    }

    mutating func moveCategory(by step: Int) {
        guard !categories.isEmpty else { return }
        selectedCategory = (selectedCategory + step + categories.count) % categories.count
        selectedRow = 0
    }

    mutating func moveRow(by step: Int) {
        selectRow(selectedRow + step)
    }

    mutating func selectRow(_ index: Int) {
        selectedRow = rows.isEmpty ? 0 : min(max(index, 0), rows.count - 1)
    }

    /// New rows keep the category and the nearest row.
    mutating func replace(_ categories: [ItemListCategory]) {
        self.categories = categories
        selectedCategory = min(selectedCategory, max(0, categories.count - 1))
        selectRow(selectedRow)
    }
}
