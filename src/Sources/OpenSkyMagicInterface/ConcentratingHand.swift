public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One hand that keeps a concentration spell going.
nonisolated public struct ConcentratingHand: Sendable {
    public let caster: ReferenceKey
    public let hand: SpellHand
    public let spell: ResolvedSpell
    public let held: Float
    /// The scaled entries of a dual cast; nil for a single cast.
    public var dualEntries: [MagicItemEffect]?

    /// What one launch carries. A dual cast leaves the left hand.
    public var payload: SpellPayload {
        var payload = spell.payload(caster: caster).dualCast(dualEntries)
        payload.hand = dualEntries == nil ? hand : .left
        return payload
    }

    public init(caster: ReferenceKey, hand: SpellHand, spell: ResolvedSpell, held: Float) {
        self.caster = caster
        self.hand = hand
        self.spell = spell
        self.held = held
    }
}

/// A concentration shout that still applies its spell, such as a dragon's fire breath.
nonisolated public struct BreathingVoice: Sendable {
    public let caster: ReferenceKey
    public let spell: ResolvedSpell

    public init(caster: ReferenceKey, spell: ResolvedSpell) {
        self.caster = caster
        self.spell = spell
    }

    public var payload: SpellPayload {
        spell.payload(caster: caster)
    }
}
