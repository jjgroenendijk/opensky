public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One hand that keeps a concentration spell going.
nonisolated public struct ConcentratingHand: Sendable {
    public let caster: ReferenceKey
    public let hand: SpellHand
    public let spell: ResolvedSpell
    public let held: Float

    public init(caster: ReferenceKey, hand: SpellHand, spell: ResolvedSpell, held: Float) {
        self.caster = caster
        self.hand = hand
        self.spell = spell
        self.held = held
    }
}
