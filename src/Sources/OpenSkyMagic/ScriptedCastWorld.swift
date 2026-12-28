public import OpenSkyFormatsESM
public import OpenSkyMagicInterface
import simd

/// What a scripted cast reads from the world and launches in it.
@MainActor
public protocol ScriptedCastWorld {
    /// Whether the cell of `key`, an actor or an object, is loaded.
    func isLoaded(_ key: ReferenceKey) -> Bool
    /// The magic point of the model of `key`. Without one it is 0.7 of an actor's height, or
    /// the middle of an object.
    func castingPoint(of key: ReferenceKey) -> SIMD3<Float>?
    /// The actor `key` fights; nil out of combat and for the player.
    func combatTarget(of key: ReferenceKey) -> ReferenceKey?
    /// Launches the payload's projectile from `source`, aimed as a scripted cast aims.
    @discardableResult func fireScriptedProjectile(
        _ payload: SpellPayload, from source: ReferenceKey, toward target: ReferenceKey?
    ) -> Bool
    /// What the same aim reaches within `range`, for a spell without a projectile.
    func scriptedAim(
        from source: ReferenceKey, toward target: ReferenceKey?, within range: Float
    ) -> SpellAim
}
