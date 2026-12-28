public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

/// What the world adapters use of `MagicWorldAdapter`.
public protocol MagicWorldPort: AnyObject {
    func actorHasKeyword(_ editorID: String, on holder: ActorValueHolder) -> Bool
    func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder?
    @discardableResult func applySpellHit(_ hit: SpellHit) -> SpellHitReport
    /// The unit direction the actor aims its spells in; nil when it is not resident.
    func aimDirection(of key: ReferenceKey) -> SIMD3<Float>?
    /// The projectile `payload` launches from its caster now, or nil when it launches none.
    func spellLaunch(of payload: SpellPayload) -> SpellLaunch?
    func castReach(within range: Float) -> Float
    /// `Spell.Preload` and `Spell.Unload`: loads the art of the spell early, and lets it go.
    func preloadArt(of spell: ReferenceKey)
    func unloadArt(of spell: ReferenceKey)
    /// A shout word's cooldown: its recovery time scaled by `multiplier`.
    func shoutCooldown(recovery: Float, multiplier: Float) -> Float
    @discardableResult func staggerActor(_ key: ReferenceKey, magnitude: Float) -> Bool
    /// `strength` after the actor's "Mod Incoming Stagger" perk entry points.
    func incomingStagger(_ strength: Float, on key: ReferenceKey) -> Float
    /// Casts an `ENCH` at full strength from `caster` on `targets`; a hostile one skips
    /// the caster. Returns the actors it reached.
    @discardableResult func castEnchantment(
        _ enchantment: ReferenceKey, from caster: ReferenceKey?, on targets: [ReferenceKey]
    ) -> [ReferenceKey]
}
