// Which impact set a melee hit plays (docs/engine/melee-combat.md, impact sound).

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
}
