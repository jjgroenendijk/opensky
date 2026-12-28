// The seams scripts reach spells through. `CasterRuntime` and `SpellbookRuntime`
// conform, and the composition root hands them over as these protocols.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

/// The spells an actor knows and holds ready.
@MainActor
public protocol SpellbookAccess {
    /// Every spell the load order carries.
    var spells: SpellStore { get }

    /// `holder`'s known and readied spells.
    func state(of holder: ActorValueHolder) -> SpellbookState

    /// The resolved SPEL behind `spell`, or nil when this load order does not
    /// carry it.
    func record(_ spell: ReferenceKey) -> ResolvedSpell?

    /// Teaches `holder` one spell. Returns true when it was not already known.
    @discardableResult
    func learn(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool

    /// Removes one spell. Returns true when it was known.
    @discardableResult
    func forget(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool

    /// Readies `spell` in `hand`, displacing whatever held that hand.
    ///
    /// - Throws: `SpellbookError` when the spell cannot be readied there.
    @discardableResult
    func equip(
        _ spell: ReferenceKey,
        in hand: SpellHand,
        on holder: ActorValueHolder,
        inventory: InventoryHolder?
    ) throws -> SpellEquipChange

    /// Whether readying `spell` puts it in the voice slot, whichever hand was asked.
    func goesToVoice(_ spell: ResolvedSpell) -> Bool

    /// Whether `spell` takes both hands, whichever hand was asked.
    func takesBothHands(_ spell: ResolvedSpell) -> Bool

    /// Empties `hand`. Returns the spell that was readied there.
    @discardableResult
    func unequip(_ hand: SpellHand, on holder: ActorValueHolder) -> ReferenceKey?
}

/// Casting a spell on behalf of a script.
@MainActor
public protocol SpellCasting: AnyObject {
    /// The spellbook this caster reads.
    var spellbookAccess: any SpellbookAccess { get }

    /// Delivers one application of `spell`. Returns how many timed effects
    /// were stored.
    func apply(_ spell: ResolvedSpell, caster: ActorValueHolder) -> Int

    /// `InterruptCast`: clears each hand that holds a spell, with no refund. Returns how many
    /// hands it cleared.
    @discardableResult
    func interruptCasts(on caster: ActorValueHolder) -> Int

    /// Clears each hand that casts `spell`.
    func interruptCasts(of spell: ReferenceKey, on caster: ActorValueHolder)
}
