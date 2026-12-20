// Which impact set a melee hit plays (docs/skyrim/combat/melee.md, impact sound).

public import OpenSkyFormatsESM

nonisolated public enum MeleeImpactChoice: Sendable {
    /// The default unarmed weapon, `WEAP` `0x1F4`.
    public static let defaultUnarmedWeapon = FormID(0x1F4)

    /// The weapon's `INAM`. A hit with no weapon, or an unblocked hit with the default unarmed
    /// weapon, takes the attacker's race `NAM5` instead; a race without it keeps the `INAM`.
    public static func dataSet(
        weapon: (id: FormID?, impactSet: FormID?), raceSet: FormID?, blocked: Bool
    ) -> FormID? {
        let bare = weapon.id == nil || (!blocked && weapon.id == defaultUnarmedWeapon)
        return bare ? raceSet ?? weapon.impactSet : weapon.impactSet
    }

    /// A bash plays the shield's `BIDS`, else the weapon's `BIDS`, else the swing's set.
    public static func bashDataSet(shield: FormID?, weapon: FormID?, swing: FormID?) -> FormID? {
        shield ?? weapon ?? swing
    }

    /// The material a blocked blow strikes: a shield's `BAMT`, else the race's `NAM4`.
    /// A block with a weapon strikes the weapon's `BAMT`, and nil means no impact.
    public static func blockedMaterial(_ gear: MeleeBlockGear, race: FormID?) -> FormID? {
        gear.wearsShield ? gear.shieldMaterial ?? race : gear.weaponMaterial
    }
}

/// What a blocking actor holds, for the material a blocked blow strikes.
nonisolated public struct MeleeBlockGear: Equatable, Sendable {
    public var wearsShield: Bool
    /// The shield's `BAMT`.
    public var shieldMaterial: FormID?
    /// The right-hand weapon's `BAMT`.
    public var weaponMaterial: FormID?

    public init(wearsShield: Bool, shieldMaterial: FormID? = nil, weaponMaterial: FormID? = nil) {
        self.wearsShield = wearsShield
        self.shieldMaterial = shieldMaterial
        self.weaponMaterial = weaponMaterial
    }
}
