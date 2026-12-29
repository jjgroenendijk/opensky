// What marks the running effect of a held concentration spell, so that the next hit renews it.
// See docs/skyrim/magic/held-spells.md.

/// Which entry of its spell a held effect came from. Entries with equal values are one entry.
nonisolated public struct HeldEntry: Equatable, Sendable {
    /// The `EFIT` area, feet.
    public let area: UInt32
    /// Its place among the spell's entries with the same magic effect and area.
    public let place: Int

    public init(area: UInt32, place: Int) {
        self.area = area
        self.place = place
    }
}

/// What ends a held effect.
nonisolated public enum HeldEffectEnd: Equatable, Sendable {
    /// Its duration and taper, as for any effect. The end of the cast is not tested.
    case time
    /// The cast alone.
    case cast
    /// The cast, a distance from the caster above `reach`, or its duration when above 0.
    case castInReach(Float)
}

/// The held side of a running effect.
nonisolated public struct HeldEffect: Equatable, Sendable {
    public let entry: HeldEntry
    /// The casting hand. Nil for a shout and a script's cast.
    public let hand: SpellHand?
    public let end: HeldEffectEnd
    /// How many hits reached it after the first, refused ones too.
    public var renewals: UInt32 = 0

    public init(entry: HeldEntry, hand: SpellHand?, end: HeldEffectEnd) {
        self.entry = entry
        self.hand = hand
        self.end = end
    }
}

/// A held cast whose effects are being applied right now.
nonisolated public struct HeldCast: Equatable, Sendable {
    /// How the cast bounds its effects. The reach comes from each entry's area.
    public enum Bound: Equatable, Sendable {
        case time
        case cast
        case castInReach
        /// The reach bounds an effect with an area; one without lasts as long as the cast.
        case castInArea
    }

    public let hand: SpellHand?
    public let bound: Bound
    /// What a dual cast multiplies a magnitude by.
    public let dualFactor: Float

    public init(hand: SpellHand?, bound: Bound, dualFactor: Float) {
        self.hand = hand
        self.bound = bound
        self.dualFactor = dualFactor
    }
}
