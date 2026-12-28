// The magic half of the native-to-world seam. `spellState(for:)` returns one
// observation, so related reads cannot straddle a write. Learning goes through
// `SpellbookRuntime`, dispelling through `ActiveEffectRuntime`, and
// `Spell.Cast` through `CasterRuntime`. See docs/skyrim/scripting/papyrus-spell-natives.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// One actor's magic as a Papyrus native sees it.
nonisolated public struct PapyrusSpellState: Equatable, Sendable {
    /// SPEL and SCRL records this actor knows.
    public let knownSpells: Set<ReferenceKey>
    /// Every keyword those effects carry, resolved once so
    /// `HasMagicEffectWithKeyword` is a set membership test rather than a walk
    /// back through the record store.
    public let effectKeywords: Set<ReferenceKey>
    /// The spell readied in each hand, absent for a hand holding none.
    public let handSpells: [SpellHand: ReferenceKey]
    /// The power in the voice slot; nil when it holds a shout or nothing.
    public let voicePower: ReferenceKey?
    /// The MGEF of every effect in the actor's list, inactive ones too.
    public let activeEffects: Set<ReferenceKey>

    public init(
        knownSpells: Set<ReferenceKey> = [],
        activeEffects: Set<ReferenceKey> = [],
        effectKeywords: Set<ReferenceKey> = [],
        handSpells: [SpellHand: ReferenceKey] = [:],
        voicePower: ReferenceKey? = nil
    ) {
        self.knownSpells = knownSpells
        self.effectKeywords = effectKeywords
        self.handSpells = handSpells
        self.voicePower = voicePower
        self.activeEffects = activeEffects
    }

    /// The spell `source` holds. Nothing in the game fills the instant source.
    public func spell(in source: CastingSource) -> ReferenceKey? {
        source == .voice ? voicePower : source.hand.flatMap { handSpells[$0] }
    }
}

/// Magic state and mutations a Papyrus native may perform.
@MainActor
public protocol PapyrusWorldMagicBridge: Sendable {
    /// One observation of the magic acting on and known to `key`, or nil when
    /// this session runs no spellbook — a synthetic session with no SPEL index.
    func spellState(for key: ReferenceKey) -> PapyrusSpellState?

    /// Teaches `actor` one spell.
    ///
    /// - Returns: true when the spell was not already known, which is what
    ///   "True on success" means for an add that changes nothing.
    @discardableResult
    func addSpell(_ spell: ReferenceKey, to actor: ReferenceKey) -> Bool

    /// Takes back a spell a script or a book gave: it leaves the hands and the voice slot,
    /// and its cast stops. A spell of the actor's record or race stays. The effects of an
    /// ability, disease, or addiction end either way.
    ///
    /// - Returns: true when the spell left the list.
    @discardableResult
    func removeSpell(_ spell: ReferenceKey, from actor: ReferenceKey) -> Bool

    /// Readies `spell` in the hand `source` names. A two-hand spell takes both hands and a
    /// power the voice slot, whatever the source. The actor learns nothing.
    ///
    /// - Returns: false when there is no spellbook, when the record is not one
    ///   this load order carries, or when the spell's ETYP offers no such hand.
    @discardableResult
    func equipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool

    /// Clears the place where `spell` would go, whatever spell, power, or shout is there.
    ///
    /// - Returns: false when there is no spellbook or no such spell.
    @discardableResult
    func unequipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool

    /// Removes every effect on `actor` that came from `spell`.
    ///
    /// - Returns: how many effects were removed.
    @discardableResult
    func dispelSpell(_ spell: ReferenceKey, on actor: ReferenceKey) -> Int

    /// Removes every effect on `actor` that a dispel is allowed to touch.
    ///
    /// - Returns: how many effects were removed.
    @discardableResult
    func dispelAllSpells(on actor: ReferenceKey) -> Int

    /// `InterruptCast`: stops every cast the reference has running, with no refund.
    ///
    /// - Returns: how many casts it stopped.
    @discardableResult
    func interruptCasts(by caster: ReferenceKey) -> Int

    /// Casts `spell` from `source` at once, optionally at a named target.
    ///
    /// - Returns: false when there is no caster runtime, when this load order
    ///   carries no such record, or when the source is not an actor the
    ///   session tracks values for.
    /// `blame` is the actor `RemoteCast` credits with the hit.
    @discardableResult
    func castSpell(
        _ spell: ReferenceKey, from source: ReferenceKey, at target: ReferenceKey?,
        blame: ReferenceKey?
    ) -> Bool
}
