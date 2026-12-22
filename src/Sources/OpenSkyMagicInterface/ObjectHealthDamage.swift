// The damage a spell's record gives a destructible object that its projectile strikes.
// See docs/skyrim/scripting/papyrus-destruction.md#spell-projectiles.

import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public enum ObjectHealthDamage {
    /// The magnitudes of the detrimental effects on `Health`, as the record writes them.
    public static func total(of effects: [ResolvedSpellEffect]) -> Float {
        effects.reduce(0) { $0 + amount(magnitude: $1.item.magnitude, of: $1.effect) }
    }

    /// What one effect of `magnitude` adds to the total.
    static func amount(magnitude: Float, of effect: ResolvedMagicEffect?) -> Float {
        magnitude * share(of: effect?.effect.data)
    }

    /// 1 for `Health` as the first value, plus the weight when `Health` is the second one.
    private static func share(of data: MagicEffectData?) -> Float {
        guard
            let data, data.flags.contains(.detrimental), !data.flags.contains(.noMagnitude)
        else { return 0 }
        let health = ActorValueIdentity.index(named: "Health")
        return (data.relatedActorValue == health ? 1 : 0)
            + (data.secondActorValue == health ? data.secondActorValueWeight : 0)
    }
}
