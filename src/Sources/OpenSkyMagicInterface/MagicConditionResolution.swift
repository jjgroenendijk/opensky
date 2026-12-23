// Magic state per actor for the magic condition functions. See
// docs/skyrim/scripting/condition-functions.md and docs/skyrim/magic/spellcasting.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One actor's magic as a condition sees it.
nonisolated public struct MagicConditionState: Equatable, Sendable {
    /// SPEL and SCRL records this actor knows.
    public var knownSpells: Set<ReferenceKey>
    /// The MGEF behind every effect currently acting on this actor.
    public var activeEffects: Set<ReferenceKey>
    /// The SPEL, ALCH, INGR or ENCH record each of those effects came from.
    public var effectSources: Set<ReferenceKey>
    /// The spell readied in each hand, absent for a hand holding none.
    public var handSpells: [SpellHand: ReferenceKey]
    /// Hands with a cast in flight — charging, ready or concentrating.
    public var castingHands: Set<SpellHand>
    /// The spell of the word an actor shouts, until it leaves.
    public var voicedSpell: ReferenceKey?
    /// 0, 1, or 2 for the word the actor's shout reached; nil with no shout.
    public var shoutVariation: Int?
    /// MGEFs the spells acting on this actor can apply, active or not
    /// (`MagicEffectReach`).
    public var potentialEffects: Set<ReferenceKey> = []
    /// Both hands cast one spell together right now.
    public var isDualCasting = false
    /// `IsWardState`: 0 none, 1 a ward is up, 2 a ward just broke.
    public var wardState: Int32 = 0

    public init(
        knownSpells: Set<ReferenceKey> = [],
        activeEffects: Set<ReferenceKey> = [],
        effectSources: Set<ReferenceKey> = [],
        handSpells: [SpellHand: ReferenceKey] = [:],
        castingHands: Set<SpellHand> = []
    ) {
        self.knownSpells = knownSpells
        self.activeEffects = activeEffects
        self.effectSources = effectSources
        self.handSpells = handSpells
        self.castingHands = castingHands
    }

    /// Built from the runtime components, so the app and a test agree on how
    /// a component becomes a condition fact.
    public init(
        spellbook: SpellbookState,
        effects: ActiveEffectState,
        castingHands: Set<SpellHand> = [],
        record: (ReferenceKey) -> ResolvedSpell? = { _ in nil }
    ) {
        self.init(
            knownSpells: Set(spellbook.known),
            activeEffects: Set(effects.effects.map(\.effect)),
            effectSources: Set(effects.effects.map(\.source.record)),
            handSpells: SpellHand.allCases.reduce(into: [:]) { table, hand in
                table[hand] = spellbook.spell(in: hand)
            },
            castingHands: castingHands
        )
        potentialEffects = MagicEffectReach.potentialEffects(
            known: spellbook.known, sources: effectSources, record: record
        ).union(activeEffects)
    }

    /// Whether a spell acting on this actor can apply `effect`, as `HasMagicEffect`
    /// asks.
    func canApply(_ effect: ReferenceKey) -> Bool {
        activeEffects.contains(effect) || potentialEffects.contains(effect)
    }

    var isCasting: Bool {
        !castingHands.isEmpty
    }

    /// Equipping fills only the two hands, so Voice and Instant hold no chosen spell.
    func chosenSpell(in source: CastingSource) -> ReferenceKey? {
        source.hand.flatMap { handSpells[$0] }
    }

    /// The spell being cast through `source` now, else its chosen spell.
    func castOrChosenSpell(in source: CastingSource) -> ReferenceKey? {
        source == .voice ? voicedSpell : chosenSpell(in: source)
    }
}

/// Which hand or slot a casting-source parameter or Papyrus argument names.
/// Values from xEdit `wbCastingSourceEnum` (Core/wbDefinitionsTES5.pas).
nonisolated public enum CastingSource: Int32, CaseIterable, Sendable {
    case left = 0
    case right = 1
    case voice = 2
    case instant = 3

    /// Nil for voice and instant, which equipping never fills.
    public var hand: SpellHand? {
        switch self {
        case .left: .left
        case .right: .right
        case .voice, .instant: nil
        }
    }
}

/// Every actor's magic state plus the SPEL and MGEF stores the parameters
/// resolve against.
nonisolated public struct MagicConditionResolution: Sendable {
    public let facts: ActorConditionFacts<SpellStore, MagicConditionState>
    /// Load-order MGEF lookup, for an effect's keyword list.
    public let effects: MagicEffectStore?

    public static let empty = MagicConditionResolution()

    public init(
        spells: SpellStore? = nil,
        effects: MagicEffectStore? = nil,
        sourcePlugin: String? = nil,
        states: [ReferenceKey: MagicConditionState] = [:]
    ) {
        facts = ActorConditionFacts(store: spells, sourcePlugin: sourcePlugin, facts: states)
        self.effects = effects
    }

    /// Load-order SPEL and SCRL lookup, for the readied spell's SPIT header.
    var spells: SpellStore? {
        facts.store
    }

    public func state(of reference: ReferenceKey) -> MagicConditionState? {
        facts.fact(of: reference)
    }

    /// The record need not exist in either store: `IsSpellTarget` names
    /// potions and enchantments as readily as spells.
    func key(of formID: FormID) -> ReferenceKey? {
        if let key = facts.resolvedKey(of: formID) {
            return key
        }
        guard
            let sourcePlugin = facts.sourcePlugin,
            let resolved = effects?.resolvedID(formID, fromPlugin: sourcePlugin)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    /// Nil when no effect store is wired, which keeps "no MGEF records" apart
    /// from "no effect on this actor carries that keyword".
    func hasEffectKeyword(_ keyword: ReferenceKey, on state: MagicConditionState) -> Bool? {
        guard let effects else { return nil }
        return state.activeEffects.union(state.potentialEffects).contains { effect in
            guard let record = effects.effect(key: effect) else { return false }
            return effects.keywordKeys(of: record).contains(keyword)
        }
    }
}

nonisolated extension MagicConditionResolution: ConditionResolution {}

nonisolated extension ConditionContext {
    /// Empty when no magic runtime is wired, so every magic function is a
    /// reason-tagged false rather than an actor who has learned nothing.
    public var magic: MagicConditionResolution {
        _read { yield self[resolution: MagicConditionResolution.self] }
        set { self[resolution: MagicConditionResolution.self] = newValue }
    }
}
