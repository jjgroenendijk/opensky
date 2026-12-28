// The number under the crosshair's prompt for a loose weapon or armour piece, with its
// label from `sHUDDamage` or `sHUDArmorRating`. The movie formats the two values.
// See docs/skyrim/ui/hud.md#crosshair-item-stat.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

nonisolated public enum HUDItemStatText: String, GameSettingTextKey {
    case damage = "sHUDDamage"
    case armorRating = "sHUDArmorRating"

    public var fallback: String {
        switch self {
        case .damage: "DAMAGE"
        case .armorRating: "ARMOR RATING"
        }
    }
}

/// One value and its label, the `aFieldValue` and `aFieldText` of `SetCrosshairTarget`.
nonisolated public struct HUDItemStat: Equatable, Sendable {
    public let value: Double
    public let label: String

    /// The damage of a weapon or ammunition, or an armour piece's rating, as the player
    /// would get it. Nil for every other item.
    public static func of(
        _ card: InventoryItemCard?, item: FormID, stats: ShownGearStats = .base,
        texts: GameSettingTexts<HUDItemStatText>
    ) -> Self? {
        guard let card else { return nil }
        // Ammunition has a damage here, though its item card shows none.
        if let damage = stats.damage(item, 0) ?? card.damage {
            return Self(value: Double(damage), label: texts[.damage])
        }
        if let rating = card.armourRating.map({ stats.armour(item, 0) ?? $0 }) {
            return Self(value: Double(rating), label: texts[.armorRating])
        }
        return nil
    }
}

/// What the prompt shows beside the text of an item that lies in the world.
nonisolated public struct HUDTargetItem: Equatable, Sendable {
    public let weight: Float
    public let value: Int32
    public let stat: HUDItemStat?

    public init(weight: Float, value: Int32, stat: HUDItemStat?) {
        self.weight = weight
        self.value = value
        self.stat = stat
    }
}
