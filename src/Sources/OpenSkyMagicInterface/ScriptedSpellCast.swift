// A cast that a script orders. See docs/skyrim/scripting/papyrus-spell-natives.md.

public import OpenSkyFormatsESM

/// One `Spell.Cast`, `Spell.RemoteCast`, `Scroll.Cast`, or `Actor.DoCombatSpellApply` call.
nonisolated public struct ScriptedSpellCast: Equatable, Sendable {
    public let spell: ReferenceKey
    /// The actor or object the spell leaves from.
    public let source: ReferenceKey
    public let target: ReferenceKey?
    /// The actor `RemoteCast` blames. It counts only when the source is no actor.
    public let blame: ReferenceKey?
    /// `DoCombatSpellApply`: the cast may have to pay its cost, and it sends `OnSpellCast`.
    public var isCombatApply = false

    public init(
        spell: ReferenceKey, source: ReferenceKey, target: ReferenceKey?,
        blame: ReferenceKey? = nil
    ) {
        self.spell = spell
        self.source = source
        self.target = target
        self.blame = blame
    }
}

/// Why a scripted cast did not start.
nonisolated public enum ScriptedCastRefusal: Equatable, Sendable {
    case unknownSpell
    /// An ability, disease, or addiction, which nobody casts.
    case permanentSpell
    case sourceNotLoaded
    case insufficientMagicka
}

/// A concentration spell that a script started and that still runs.
nonisolated public struct ScriptedChannel: Equatable, Sendable {
    public let source: ReferenceKey
    public let target: ReferenceKey?
    public let payload: SpellPayload
    public let held: Float

    public init(
        source: ReferenceKey, target: ReferenceKey?, payload: SpellPayload, held: Float
    ) {
        self.source = source
        self.target = target
        self.payload = payload
        self.held = held
    }
}

/// Casts spells for scripts. Each source has one such cast, apart from its hands and voice.
@MainActor
public protocol ScriptedSpellCasting {
    /// Nil when the cast started.
    @discardableResult func cast(_ cast: ScriptedSpellCast) -> ScriptedCastRefusal?
    /// Ends the running cast of `source`. False when it has none.
    @discardableResult func interrupt(_ source: ReferenceKey) -> Bool
    var channels: [ScriptedChannel] { get }
}
