public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Starts and ends the effects of the spells an actor carries: abilities, diseases, and
/// addictions. A caught disease is only effects; the spellbook does not hold it.
/// See docs/skyrim/magic/active-effects.md#effects-of-abilities.
@MainActor
public protocol CarriedSpellControl {
    /// Starts `spell` for `AddSpell`. False when an effect of it is live, or none lands.
    @discardableResult func startAdded(
        _ spell: ReferenceKey, on holder: ActorValueHolder
    ) -> Bool
    /// Gives `holder` a disease by contact. False when it has it, or no effect lands.
    @discardableResult func contract(
        _ disease: ReferenceKey, on holder: ActorValueHolder
    ) -> Bool
    /// Ends the effects of `spell` for `RemoveSpell`, whether or not the spell itself goes.
    func endRemoved(_ spell: ReferenceKey, on holder: ActorValueHolder)
    /// Starts every carried spell of the record, the race, and the aliases of `holder` that
    /// has no live effect, as when its body is built.
    func startRecordSpells(on holder: ActorValueHolder)
}
