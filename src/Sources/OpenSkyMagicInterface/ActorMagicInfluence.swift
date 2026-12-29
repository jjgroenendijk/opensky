// What running magic effects make an actor do, read by the combat loop. Calm,
// Frenzy, Demoralize, Rally, Turn Undead, Paralysis, and Etherealize act through
// this, not through an actor value. See docs/skyrim/magic/archetypes.md.

import Foundation

/// The behaviour one actor's running effects force on it.
nonisolated public struct ActorMagicInfluence: Equatable, Sendable {
    /// Calm, with no later Frenzy: the actor does not fight.
    public var isCalmed = false
    /// Frenzy, with no later Calm: the actor attacks.
    public var isFrenzied = false
    /// Demoralize or Turn Undead: the actor runs away.
    public var isFrightened = false
    /// Rally: the actor does not run away.
    public var isRallied = false
    /// Paralysis: the actor cannot move or attack.
    public var isParalysed = false
    /// Etherealize: the actor deals and takes no damage.
    public var isEthereal = false

    /// A summon that plays its arrival clip: it does not act yet.
    public var isArriving = false

    public static let none = ActorMagicInfluence()

    public init(
        isCalmed: Bool = false,
        isFrenzied: Bool = false,
        isFrightened: Bool = false,
        isRallied: Bool = false,
        isParalysed: Bool = false,
        isEthereal: Bool = false
    ) {
        self.isCalmed = isCalmed
        self.isFrenzied = isFrenzied
        self.isFrightened = isFrightened
        self.isRallied = isRallied
        self.isParalysed = isParalysed
        self.isEthereal = isEthereal
    }

    /// Whether the actor flees. Rally wins over fear, because it sets the same
    /// confidence to its maximum.
    public var flees: Bool {
        isFrightened && !isRallied
    }

    /// Whether the actor refuses to fight.
    public var refusesCombat: Bool {
        isCalmed || isParalysed || isArriving
    }

    /// Whether nothing forces any behaviour.
    var isNone: Bool {
        self == .none
    }
}
