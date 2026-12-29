// The engine-side inventory list, grouped by the categories
// `inventorymenu.swf` filters by (docs/skyrim/ui/inventory-menu.md). The movie
// bridge and agent control both read it, so they cannot disagree.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

/// One item row: the stack plus everything the row displays.
///
/// The name is resolved once, here, rather than at each display site — a row
/// whose form no loaded plugin describes still names something (see
/// `InventoryMenuModel.name(of:in:)`), and a menu must never render an empty
/// row.
nonisolated public struct InventoryMenuEntry: Equatable, Sendable {
    public let item: FormID
    public let name: String
    public let count: Int32
    /// Per-item weight, not the stack total. The movie's row shows the unit
    /// weight beside the count, and the stack total is a sum the readout does.
    public let weight: Float
    /// Per-item gold value, likewise before multiplying by `count`.
    public let value: Int32
    public internal(set) var isEquipped: Bool
    /// The record family the item came from, or nil when no loaded plugin
    /// describes the form. A nil family lands in `.miscellaneous` for
    /// filtering, because dropping the row entirely would hide an item the
    /// player is genuinely carrying.
    public let family: ItemDefinition.Family?
    /// How many of `count` are stolen. Honest and stolen copies share one row,
    /// because two identical rows could not be told apart.
    public let stolenCount: Int32
    /// An `ALCH` with the food flag, which the Food tab takes instead of Potions.
    public let isFood: Bool
    public let isFavourite: Bool
    /// A running quest holds the item in a Quest Object alias.
    public var isQuestItem = false
    /// The hands a worn weapon or torch holds; empty for anything else.
    public var hands: HandSlots = []
    /// A potion the game files under Misc, by its forge keyword.
    public var isMiscPotion = false
    /// The soul in a soul gem: the copy's own, else the record's. Empty for anything else.
    public var soul = SoulLevel.empty
    /// The best of its gear class in the list, which the row shows with a star.
    public var isBestInClass = false
    /// Taking it is a theft, which draws the name in red. Only the container menu sets it.
    public var isStealing: Bool?
    /// The copy this row stands for when the item's copies differ, one row per kind as
    /// the game shows them; nil when every copy is alike. A row action acts on it.
    public var copy: ItemCopy?

    public init(
        item: FormID,
        name: String,
        count: Int32,
        weight: Float,
        value: Int32,
        isEquipped: Bool,
        family: ItemDefinition.Family?,
        stolenCount: Int32 = 0,
        isFood: Bool = false,
        isFavourite: Bool = false
    ) {
        self.item = item
        self.name = name
        self.count = count
        self.weight = weight
        self.value = value
        self.isEquipped = isEquipped
        self.family = family
        self.stolenCount = stolenCount
        self.isFood = isFood
        self.isFavourite = isFavourite
    }

    /// Whether any copy in this row is stolen, which is what the "Stolen"
    /// marker shows. "As long as this tag is present, the item is considered
    /// stolen" (<https://en.uesp.net/wiki/Skyrim:Crime>).
    var isStolen: Bool {
        stolenCount > 0
    }

    var totalWeight: Float {
        weight * Float(count)
    }

    var totalValue: Int64 {
        Int64(value) * Int64(count)
    }
}

/// One tab of the category list, grouped by `ItemDefinition.Family`. The
/// movie's own `InventoryDefines` constants are read from the loaded movie,
/// never reproduced here.
nonisolated public struct InventoryMenuCategory: Equatable, Sendable {
    public let label: String
    public let families: Set<ItemDefinition.Family>
    /// Splits `ALCH` rows: true takes only food, false only potions, nil both.
    public let food: Bool?
    /// The Favorites tab, which takes the marked rows of any family.
    public let favourites: Bool

    public init(
        label: String, families: Set<ItemDefinition.Family>, food: Bool? = nil,
        favourites: Bool = false
    ) {
        self.label = label
        self.families = families
        self.food = food
        self.favourites = favourites
    }

    /// Whether `entry` belongs in this category. An empty family set is the
    /// "All" tab and takes everything.
    func accepts(_ entry: InventoryMenuEntry) -> Bool {
        guard !favourites else { return entry.isFavourite }
        guard !families.isEmpty else { return true }
        guard !entry.isMiscPotion else { return families.contains(.miscellaneous) }
        guard food == nil || food == entry.isFood else { return false }
        return families.contains(entry.family ?? .miscellaneous)
    }

    /// The tabs in the game's order, named by `texts`. Only the player's own inventory
    /// has a Favorites tab.
    public static func tabs(
        texts: InventoryMenuTexts, favourites: Bool = false
    ) -> [InventoryMenuCategory] {
        func tab(
            _ tab: InventoryMenuTexts.Tab, _ families: Set<ItemDefinition.Family>,
            food: Bool? = nil
        ) -> InventoryMenuCategory {
            InventoryMenuCategory(label: texts.label(tab), families: families, food: food)
        }
        let favouritesTab = InventoryMenuCategory(
            label: texts.label(.favorites), families: [], favourites: true
        )
        return (favourites ? [favouritesTab] : []) + [
            tab(.all, []),
            tab(.weapons, [.weapon, .ammunition]),
            tab(.apparel, [.armor]),
            tab(.potions, [.ingestible], food: false),
            tab(.scrolls, [.scroll]),
            tab(.food, [.ingestible], food: true),
            tab(.ingredients, [.ingredient]),
            tab(.books, [.book]),
            tab(.keys, [.key]),
            tab(.misc, [.miscellaneous, .soulGem, .apparatus, .light])
        ]
    }

    public static let engineOrder = tabs(texts: .vanilla)
}

/// The whole list one owner presents: its categories, the rows inside the
/// selected one, and the two totals the vanilla menu keeps on screen.
nonisolated public struct InventoryMenuModel: Equatable, Sendable {
    /// Every row the owner carries, before category filtering, sorted by name.
    public internal(set) var allEntries: [InventoryMenuEntry]
    public let categories: [InventoryMenuCategory]
    public private(set) var selectedCategoryIndex: Int
    public private(set) var selectedIndex: Int
    /// Total carried weight across every row. The app sets the perk-adjusted total.
    public var carriedWeight: Float
    /// The owner's gold, which is an ordinary stack rather than a currency
    /// field — see `ItemDefinitionStore.vanillaGoldFormID`.
    public let gold: Int32
    /// The names of the souls in the rows' gems.
    public var soulTexts = SoulTexts.vanilla
    /// Open while the player picks how many of a stack to drop.
    public var quantity: InventoryQuantityPrompt?

    public static let empty = InventoryMenuModel(
        allEntries: [], categories: [], carriedWeight: 0, gold: 0
    )

    public init(
        allEntries: [InventoryMenuEntry],
        categories: [InventoryMenuCategory],
        carriedWeight: Float,
        gold: Int32
    ) {
        self.allEntries = allEntries
        self.categories = categories
        self.carriedWeight = carriedWeight
        self.gold = gold
        // The menu opens on All, not on the Favorites tab before it.
        selectedCategoryIndex = categories.firstIndex { $0.families.isEmpty && !$0.favourites }
            ?? 0
        selectedIndex = 0
    }

    /// Marks the rows of `items` as quest items.
    public mutating func markQuestItems(_ items: Set<FormID>) {
        guard !items.isEmpty else { return }
        for index in allEntries.indices where items.contains(allEntries[index].item) {
            allEntries[index].isQuestItem = true
        }
    }

    mutating func markTheft(_ isTheft: (InventoryMenuEntry) -> Bool) {
        for index in allEntries.indices {
            allEntries[index].isStealing = isTheft(allEntries[index])
        }
    }

    /// Gives the star to the best row of each gear class.
    public mutating func markBestInClass(_ rule: BestInClass) {
        setBestInClass(rule.marks(allEntries))
    }

    mutating func setBestInClass(_ marked: Set<Int>) {
        for index in allEntries.indices {
            allEntries[index].isBestInClass = marked.contains(index)
        }
    }

    /// Drops the rows of `items`, as a real jail hides the player's quest items.
    public mutating func hide(_ items: Set<FormID>) {
        guard !items.isEmpty else { return }
        allEntries.removeAll { items.contains($0.item) }
    }

    // MARK: - Reading

    /// The rows the selected category shows, which is what the movie's
    /// `EntriesA` is filled from.
    public var entries: [InventoryMenuEntry] {
        guard categories.indices.contains(selectedCategoryIndex) else {
            return allEntries
        }
        return allEntries.filter(categories[selectedCategoryIndex].accepts)
    }

    public var selectedEntry: InventoryMenuEntry? {
        let rows = entries
        guard rows.indices.contains(selectedIndex) else { return nil }
        return rows[selectedIndex]
    }

    public var categoryLabels: [String] {
        categories.map(\.label)
    }

    // MARK: - Navigation

    /// Moves the row selection by `offset`, clamped rather than wrapped: a
    /// vanilla list stops at its ends, and wrapping past the last row is how a
    /// held key silently returns to the top.
    public mutating func moveSelection(by offset: Int) {
        let rows = entries.count
        guard rows > 0 else {
            selectedIndex = 0
            return
        }
        selectedIndex = min(max(selectedIndex + offset, 0), rows - 1)
    }

    /// Switches category by `offset` and returns the row selection to the top —
    /// the new category's rows are a different list, so keeping the old index
    /// would land on an unrelated item.
    ///
    /// Wraps, so holding "next category" cycles the tabs rather than sticking
    /// at the last one.
    public mutating func moveCategory(by offset: Int) {
        let count = categories.count
        guard count > 0 else {
            selectedCategoryIndex = 0
            selectedIndex = 0
            return
        }
        let raw = (selectedCategoryIndex + offset) % count
        selectedCategoryIndex = raw < 0 ? raw + count : raw
        selectedIndex = 0
    }

    public mutating func selectCategory(_ index: Int) {
        guard categories.indices.contains(index) else { return }
        selectedCategoryIndex = index
        selectedIndex = 0
    }

    public mutating func select(_ index: Int) {
        guard entries.indices.contains(index) else { return }
        selectedIndex = index
    }
}

/// The quantity slider: how many of one stack the next drop moves.
nonisolated public struct InventoryQuantityPrompt: Equatable, Sendable {
    public let item: FormID
    public let name: String
    public let maximum: Int32
    /// What the count is for: "Drop", "Take", "Store", "Buy", or "Sell".
    public let verb: String
    /// Starts at the whole stack, as the movie's `ShowQuantityMenu` sets it.
    public private(set) var value: Int32

    /// `InventoryDefines.QUANTITY_MENU_COUNT_LIMIT` in the vanilla movie: a stack of
    /// at most this many drops one without asking.
    public static let countLimit: Int32 = 5

    /// The prompt a move of `count` copies opens, or nil when it moves one at once.
    public static func asking(
        item: FormID, name: String, count: Int32, verb: String = "Drop"
    ) -> Self? {
        count > countLimit ? Self(item: item, name: name, maximum: count, verb: verb) : nil
    }

    public init(item: FormID, name: String, maximum: Int32, verb: String = "Drop") {
        self.item = item
        self.name = name
        self.maximum = max(1, maximum)
        self.verb = verb
        value = self.maximum
    }

    /// Moves the count by `step`, kept between 1 and the stack.
    public mutating func adjust(by step: Int32) {
        value = min(max(1, value &+ step), maximum)
    }

    public var text: String {
        "\(verb) how many \(name)? \(value) of \(maximum)"
    }
}

nonisolated extension InventoryMenuEntry {
    /// One row as `openskycli game` reads it: name, count, flags, weight, and value.
    public var readoutLine: String {
        let countText = count == 1 ? "" : " ×\(count)"
        let equipped = isEquipped ? " [equipped]" : ""
        // "Stolen items in your inventory will be marked with the word 'Stolen'"
        // (<https://en.uesp.net/wiki/Skyrim:Crime>). The flag is per copy.
        let stolen = switch stolenCount {
        case 0: ""
        case count: " [stolen]"
        default: " [\(stolenCount) stolen]"
        }
        let quest = isQuestItem ? " [quest]" : ""
        let weightText = unsafe String(format: "%.1f", weight)
        let flags = equipped + stolen + quest
        return "\(name)\(countText)\(flags) · \(weightText) wt · \(value) gold"
    }
}
