import simd

/// Applying one landed spell. A projectile, a target-actor cast and a beam land the
/// same way, so the session implements it once.
@MainActor
public protocol SpellHitApplying: AnyObject {
    /// Applies one landed spell to the actors it reached.
    ///
    /// - Returns: what was applied. `SpellHitReport.none` when the session has
    ///   no effect runtime, which a synthetic scene is, so a spell that could
    ///   not be applied is reported rather than counted as landed.
    @discardableResult
    func applySpellHit(_ hit: SpellHit) -> SpellHitReport
    /// A spell met a surface and reached nobody. Light stays at the point, as
    /// Magelight does.
    func spellLanded(_ payload: SpellPayload, at point: SIMD3<Float>)
    /// A spell passed through the world, which sets off the cast runes on its way.
    func touchRunes(_ touch: RuneTouch)
}

extension SpellHitApplying {
    public func spellLanded(_: SpellPayload, at _: SIMD3<Float>) {}

    public func touchRunes(_: RuneTouch) {}
}
