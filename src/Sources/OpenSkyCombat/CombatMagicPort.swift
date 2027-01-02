// What the magic of an NPC fighter reads of the session, and what it asks the session to do
// (docs/skyrim/combat/npc-casting.md, docs/skyrim/combat/npc-shouts.md).

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

/// The voice of one fighter.
nonisolated public struct CombatVoice: Equatable, Sendable {
    /// The graph's `bVoiceReady`; false for a body with no graph.
    public var isReady = false
    /// The seconds before the next shout may start.
    public var recovery: Float = 0
    public var isCasting = false
    /// A shout has begun and its spell has not left yet.
    public var holdsSpell = false

    public init() {}
}

/// What one fighter has to cast with now.
nonisolated public struct CombatCaster: Equatable, Sendable {
    public var magicka: Float = 0
    public var magickaMaximum: Float = 0
    /// Per second.
    public var magickaRegeneration: Float = 0
    public var phases: [SpellHand: SpellCastPhase] = [:]
    /// The spell or scroll readied in each hand.
    public var readied: [SpellHand: ReferenceKey] = [:]
    /// The charge left on the staff in each hand.
    public var staffCharge: [SpellHand: Float] = [:]
    public var isReanimated = false
    public var voice = CombatVoice()

    public init() {}
}

/// How the race of a shouter aims (docs/skyrim/combat/npc-shouts.md#tests-before-the-start).
nonisolated public struct CombatShoutAim: Equatable, Sendable {
    /// `RACE` flag `0x10000`.
    public var alignsWithNode = false
    /// `RACE` flag `0x8000`.
    public var tracksHead = false
    /// The graph's `LookAtHeadingMaxAngle`, in radians.
    public var headingMaximum: Float = .nan
    /// From the start of the shout until its spell leaves.
    public var releaseSeconds: Float = 0

    public init() {}

    /// The graph holds the angle in degrees.
    public mutating func setHeadingMaximum(degrees: Float) {
        headingMaximum = degrees * .pi / 180
    }
}

@MainActor
public protocol CombatMagicReads {
    /// The spells, scrolls, staffs, shouts, and potions of `key`. `heldOnly` leaves out
    /// everything that is in no hand.
    func magicSources(of key: ReferenceKey, heldOnly: Bool) -> [NPCMagicSource]
    /// The spell or scroll that `key` has readied in `hand`.
    func readiedSpell(in hand: SpellHand, of key: ReferenceKey) -> ReferenceKey?
    /// Nil for an actor that cannot cast in this session.
    func caster(of key: ReferenceKey) -> CombatCaster?
    /// Whether an effect of `spell` runs on `key`.
    func isRunning(_ spell: ReferenceKey, on key: ReferenceKey) -> Bool
    /// Whether the magic effect's own conditions pass on `key` with `caster` as the target.
    func allows(
        _ effect: ResolvedSpellEffect, on key: ReferenceKey, by caster: ReferenceKey
    ) -> Bool
    /// Whether the conditions of a magic effect record pass, about any object or none.
    func holds(_ conditions: ConditionList, subject: ReferenceKey?, target: ReferenceKey?) -> Bool
    /// The present share of the maximum of the actor value at AVIF `index`.
    func share(of index: Int32, of key: ReferenceKey) -> Float?
    /// The weapon that a bound weapon effect makes, as a load-order form ID.
    func boundWeapon(of effect: ResolvedSpellEffect) -> FormID?
    /// Whether it is dark for `key` (docs/skyrim/combat/equipment.md#scores).
    func isDark(for key: ReferenceKey) -> Bool
    func isInPlainBleedout(_ key: ReferenceKey) -> Bool
    /// How `key` aims the shout with the word spell `spell`.
    func shoutAim(of key: ReferenceKey, with spell: ReferenceKey) -> CombatShoutAim
}

@MainActor
public protocol CombatMagicCalls {
    /// Starts the cast of what `hand` holds, or one dual cast led by the left hand. False when
    /// it was refused.
    func begin(in hand: SpellHand, dual: Bool, by key: ReferenceKey) -> Bool
    /// Lets the charged spell go. The graph's spell-fire event throws it.
    func release(in hand: SpellHand, by key: ReferenceKey) -> Bool
    /// Breaks the cast off. The paid part comes back unless `losesPayment`.
    func stop(in hand: SpellHand, by key: ReferenceKey, losesPayment: Bool)
    /// Starts the shout with the word spell `spell`. False when the voice cannot start.
    func shout(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool
    /// `key` drinks or eats one `item` of its own.
    func drink(_ item: FormID, by key: ReferenceKey) -> Bool
}

extension CombatMagicCalls {
    public func stop(in hand: SpellHand, by key: ReferenceKey) {
        stop(in: hand, by: key, losesPayment: false)
    }
}

public typealias CombatMagicPort = CombatMagicCalls & CombatMagicReads
