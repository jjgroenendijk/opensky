// The hit event of one spell entry that reached an actor
// (docs/skyrim/magic/spell-hit-events.md#the-effect-event).

public import OpenSkyFormatsESM

nonisolated public struct EffectHitNote: Equatable, Sendable {
    public let target: ReferenceKey
    public let caster: ReferenceKey
    /// The spell, the scroll, or the enchantment of a staff.
    public let source: ReferenceKey
    /// Set for a weapon enchantment or a poison, which name the weapon and not `source`.
    public let weapon: FormID?
    /// The `PROJ` of the magic effect, also when nothing flew.
    public let projectile: FormID?

    public init(
        target: ReferenceKey, caster: ReferenceKey, source: ReferenceKey,
        weapon: FormID? = nil, projectile: FormID? = nil
    ) {
        self.target = target
        self.caster = caster
        self.source = source
        self.weapon = weapon
        self.projectile = projectile
    }
}
