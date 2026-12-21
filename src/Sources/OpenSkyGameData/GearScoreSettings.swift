// The skill factors that an NPC's held gear is scored with.
// See docs/skyrim/items/inventory-equipment.md#what-an-npc-wears.

/// The factor an NPC's skill puts on an armour's rating and on a weapon's damage.
nonisolated public struct GearScoreSettings: Equatable, Sendable {
    public static let vanilla = GearScoreSettings()

    /// `fArmorRatingBase` and `fArmorRatingMax`.
    public var armourBase: Float = 1
    public var armourMax: Float = 2.5
    /// `fDamageSkillMin` and `fDamageSkillMax`.
    public var damageMin: Float = 1
    public var damageMax: Float = 3

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = Self()
        store.read("fArmorRatingBase", into: &settings, \.armourBase)
        store.read("fArmorRatingMax", into: &settings, \.armourMax)
        store.read("fDamageSkillMin", into: &settings, \.damageMin)
        store.read("fDamageSkillMax", into: &settings, \.damageMax)
        return settings
    }

    public func armourFactor(skill: Float) -> Float {
        armourBase + (armourMax - armourBase) * skill / 100
    }

    public func damageFactor(skill: Float) -> Float {
        damageMin + (damageMax - damageMin) * skill / 100
    }
}
