// The item card beside the inventory list: what the selected item is and does.
// See docs/skyrim/ui/inventory-menu.md.

import Foundation

nonisolated public struct InventoryItemCard: Equatable, Sendable {
    /// Which page of the vanilla item card shows the item.
    public enum Layout: Equatable, Sendable {
        case armour, weapon, book, food, potion, ingredient, key, soulGem, misc
    }

    public let layout: Layout
    public var name: String
    /// The record family's word, such as "Weapon" or "Potion".
    public let kind: String
    public var value: Int32
    public let weight: Float
    /// A weapon's damage: the base, until the menu applies skill and perks.
    public var damage: Int?
    /// An armour piece's rating: the base, until the menu applies skill and perks.
    public var armourRating: Float?
    /// The skill of an armour piece's weight class, such as "Light Armor"; empty for clothing.
    public var skillText: String?
    /// One line per effect, or "?" for an ingredient effect the player does not know.
    public let effects: [String]
    /// The enchantment and its charge, for a worn or held piece.
    public let enchantment: String?
    public let isStolen: Bool
    public let hotkey: Int?
    public let isFavourite: Bool
    public var isQuestItem = false
    /// A book's description line, or nil.
    public var description: String?

    public init(
        layout: Layout = .misc,
        name: String,
        kind: String,
        value: Int32,
        weight: Float,
        damage: Int? = nil,
        armourRating: Float? = nil,
        effects: [String] = [],
        enchantment: String? = nil,
        isStolen: Bool = false,
        hotkey: Int? = nil,
        isFavourite: Bool = false
    ) {
        self.layout = layout
        self.name = name
        self.kind = kind
        self.value = value
        self.weight = weight
        self.damage = damage
        self.armourRating = armourRating
        self.effects = effects
        self.enchantment = enchantment
        self.isStolen = isStolen
        self.hotkey = hotkey
        self.isFavourite = isFavourite
    }

    /// The card as readout lines.
    var lines: [String] {
        var lines = ["\(name) (\(kind))", "Value \(value), weight \(Self.number(weight))"]
        if let damage {
            lines.append("Damage \(damage)")
        }
        if let armourRating {
            lines.append("Armour \(Self.number(armourRating))")
        }
        lines += effects
        if let enchantment {
            lines.append(enchantment)
        }
        var marks: [String] = []
        if isFavourite {
            marks.append(hotkey.map { "favourite, hotkey \($0)" } ?? "favourite")
        }
        if isStolen {
            marks.append("stolen")
        }
        if isQuestItem {
            marks.append("quest item")
        }
        if !marks.isEmpty {
            lines.append(marks.joined(separator: ", "))
        }
        return lines
    }

    private static func number(_ value: Float) -> String {
        value.rounded() == value ? "\(Int(value))" : unsafe String(format: "%.1f", value)
    }
}
