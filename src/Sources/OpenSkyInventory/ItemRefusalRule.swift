// Item actions the game refuses with a notice: dropping a key, a quest item, or
// anything in the air, changing gear that is locked on, and marking an item that cannot be
// a favourite. See docs/skyrim/ui/inventory-menu.md#refused-actions.

public import OpenSkyGameData

nonisolated public enum ItemRefusalText: String, GameSettingTextKey {
    case cannotEquip = "sCantEquipGeneric"
    case cannotEquipWornEnchantment = "sCanNotEquipWornEnchantment"
    case cannotUnequip = "sCantUnequipGeneric"
    case cannotRemoveWorn = "sCantRemoveWornItem"
    case cannotFavourite = "sCantHotkeyItem"
    case dropInAir = "sNoJumpWarning"
    case dropKey = "sNoKeyDropWarning"
    case dropQuestItem = "sDropQuestItemWarning"
    case dropWhileActing = "sDropEquippedItemWarning"
    case noRoom = "sNotEnoughRoomWarning"
    case eatQuestItem = "sNoEatQuestItem"

    public var fallback: String {
        switch self {
        case .cannotEquip: "You cannot equip this item."
        case .cannotEquipWornEnchantment: "You cannot equip this item right now."
        case .cannotUnequip: "You cannot unequip this item."
        case .cannotRemoveWorn: "Unable to remove the worn item."
        case .cannotFavourite: "You cannot favorite that item."
        case .dropInAir: "You can not drop objects while in the air."
        case .dropKey: "You cannot drop keys."
        case .dropQuestItem: "Quest Items cannot be removed from your Inventory."
        case .dropWhileActing: "Current action must complete before item can be dropped."
        case .noRoom: "You do not have enough room to drop this object."
        case .eatQuestItem: "You can not eat quest items."
        }
    }
}

/// One item action the player asks for.
nonisolated public enum ItemRequest: Equatable, Sendable {
    case drop
    case consume
    case equip
    /// A scroll goes into a hand.
    case readyScroll
    case unequip
    case favourite
    /// Moving a worn item into a container or a trade.
    case giveWorn
}

nonisolated public struct ItemRequestFacts: Equatable, Sendable {
    public var isKey = false
    /// An item a running quest holds in a `Quest Object` alias.
    public var isQuestItem = false
    public var isEquipped = false
    /// Weapons, armour, spells, potions, food, ingredients, poisons, and scrolls.
    public var canBeFavourite = true
    /// An item of a kind that nothing can put on, such as a key.
    public var cannotBeWorn = false
    /// The mark of a script's "prevent removal" and of a bound weapon.
    public var isLockedOn = false
    /// Its enchantment cannot run beside the bound weapon enchantment already worn.
    public var isSecondBoundEnchantment = false
    public var playerIsAirborne = false
    public var playerIsAttacking = false
    public var hasDropRoom = true

    public init() {}
}

nonisolated public enum ItemRefusalRule {
    /// The refusal of `request`, or nil when it goes on.
    public static func refusal(
        _ request: ItemRequest,
        _ facts: ItemRequestFacts
    ) -> ItemRefusalText? {
        switch request {
        case .drop: dropRefusal(facts)
        case .consume: facts.isQuestItem ? .eatQuestItem : nil
        case .equip: equipRefusal(facts)
        case .readyScroll: lockRefusal(facts) ?? (facts.isQuestItem ? .eatQuestItem : nil)
        case .unequip: lockRefusal(facts)
        case .favourite: facts.canBeFavourite ? nil : .cannotFavourite
        case .giveWorn: facts.isQuestItem ? .cannotRemoveWorn : nil
        }
    }

    private static func dropRefusal(_ facts: ItemRequestFacts) -> ItemRefusalText? {
        if facts.isQuestItem {
            return .dropQuestItem
        }
        if facts.isKey {
            return .dropKey
        }
        if facts.playerIsAirborne {
            return .dropInAir
        }
        if facts.isEquipped, facts.playerIsAttacking {
            return .dropWhileActing
        }
        return facts.hasDropRoom ? nil : .noRoom
    }

    private static func equipRefusal(_ facts: ItemRequestFacts) -> ItemRefusalText? {
        if let lock = lockRefusal(facts) {
            return lock
        }
        if facts.cannotBeWorn {
            return .cannotEquip
        }
        return facts.isSecondBoundEnchantment ? .cannotEquipWornEnchantment : nil
    }

    /// One marked copy refuses every press on the row.
    private static func lockRefusal(_ facts: ItemRequestFacts) -> ItemRefusalText? {
        guard facts.isLockedOn else { return nil }
        return facts.isEquipped ? .cannotUnequip : .cannotEquip
    }
}
