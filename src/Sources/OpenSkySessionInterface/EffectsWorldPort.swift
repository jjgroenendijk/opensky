public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyScriptingInterface
public import simd

/// What the world adapters use of `EffectsWorldAdapter`.
public protocol EffectsWorldPort: AnyObject, PapyrusEffectPresenting, PapyrusTrapWorldBridge {
    /// False when the object is not destructible. NPCs notice what the player destroys.
    func applyDestructionDamage(
        _ amount: Float, to object: ReferenceKey, by attacker: ReferenceKey?
    ) -> Bool
    /// The damaged objects that may explode soon.
    var objectDangers: [ReferenceKey: ObjectDanger] { get }
    func detonateEffectExplosion(_ explosion: ReferenceKey, at position: SIMD3<Float>)
    /// The actor's posed bones in world space, by name; empty when it has no pose.
    func effectBones(of actor: ReferenceKey) -> [String: float4x4]
    var effects: any EffectsPort { get }
    func fadeOutHealthCues()
    func handleSpellHit(_ event: SpellHitEvent)
    func knockDown(_ actor: ReferenceKey, from source: SIMD3<Float>, magnitude: Float) -> Bool
    func knockDownActor(_ actor: ReferenceKey, awayFrom source: ReferenceKey, magnitude: Float)
        -> Bool
    /// The carried lights that actors hold out now, with their models.
    func heldLights() -> [HeldLight]
    /// `SetRestrained`: no push and no knockdown moves the actor.
    func isRestrained(_ actor: ReferenceKey) -> Bool
    /// An attack that is no hit: assault, crime, and combat, but no `OnHit`.
    func noteAttack(on victim: ReferenceKey, by cause: ReferenceKey)
    func nextHazardKey() -> ReferenceKey
    func placeAtMe(_ base: ReferenceKey, at anchor: ReferenceKey, count: Int) -> ReferenceKey?
    /// Places a spell's `HAZD` at a point with what its launch passes. False when none.
    @discardableResult func placeLaunchedHazard(
        _ hazard: ReferenceKey, at position: SIMD3<Float>, launch: HazardLaunch
    ) -> Bool
    /// The same at a reference's position, as the Spawn Hazard effect places it.
    @discardableResult func spawnLaunchedHazard(
        _ hazard: ReferenceKey, on anchor: ReferenceKey, launch: HazardLaunch
    ) -> Bool
    func projectileAndFlashLights() -> [RenderPointLight]
    func race(of actor: ReferenceKey) -> Race?
    func renderLight(_ key: ReferenceKey, at position: SIMD3<Float>, strength: Float)
        -> RenderPointLight?
    func resetHealthCues()
    /// Removes the weather's art at once; the sky's weather shows its own again.
    func removeWeatherEffects()
    func showMuzzleFlash(
        _ visuals: ProjectileVisuals,
        at position: SIMD3<Float>,
        along direction: SIMD3<Float>
    )
    func waterPushRace(of actor: ReferenceKey) -> WaterPushRace
}
