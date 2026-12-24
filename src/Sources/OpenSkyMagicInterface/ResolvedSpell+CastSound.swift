public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated extension ResolvedSpell {
    /// The data of the effect whose casting sound level detection hears: the costliest one.
    /// An aimed spell skips the effects that have no projectile
    /// (docs/skyrim/ai/detection-events.md#a-spell-cast).
    public var heardEffect: MagicEffectData? {
        let isAimed = data?.delivery == .aimed
        return MainMagicEffect.index(of: effects, concentration: false) {
            !isAimed || $0.effect?.effect.data?.projectile != nil
        }.flatMap { effects[$0].effect?.effect.data }
    }
}
