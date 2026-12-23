// The crafting menu's tab titles at an improve bench and an alchemy lab, and the words of
// the line under its card.
// See docs/opensky/ui/crafting-menu.md#crafting-menu.

/// The words of the line under the card.
nonisolated public enum CraftingLineText: String, GameSettingTextKey {
    case requires = "sRequirementsText"
    /// An empty place for an ingredient the lab needs.
    case ingredient = "sIngredient"
    /// The empty third place.
    case optional = "sOptional"

    public var fallback: String {
        switch self {
        case .requires: "Requires"
        case .ingredient: "Ingredient"
        case .optional: "Optional"
        }
    }
}

nonisolated public enum CraftingTabText: String, GameSettingTextKey {
    /// The one tab of an armour table.
    case armor = "sArmor"
    /// The one tab of a grindstone.
    case weapons = "sWeapons"
    case ingredients = "sIngredients"

    public var fallback: String {
        switch self {
        case .armor: "ARMOR"
        case .weapons: "WEAPONS"
        case .ingredients: "INGREDIENTS"
        }
    }
}
