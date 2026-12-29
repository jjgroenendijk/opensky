public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What the world adapters use of `ProjectileRuntime`.
public protocol ProjectileRuntimePort: AnyObject {
    associatedtype MeleeImpactResolver: MeleeImpactResolverPort
    @discardableResult func fire(
        _ shot: ProjectileShot,
        from shooter: ProjectileShooter
    ) -> LiveProjectile?
    /// One launch of a flame: `rays` hit at once. Gives the shortest hit over the range.
    @discardableResult func launchFlame(
        _ shot: ProjectileShot, from shooter: ProjectileShooter, rays: [SIMD3<Float>]
    ) -> Float
    var impacts: MeleeImpactResolver? { get }
    var live: [LiveProjectile] { get }
    /// The models that hang on actors, and spell missiles stuck in the world.
    var hung: [HungProjectile] { get }
    @discardableResult func removeArrows(hungOn actor: ReferenceKey) -> Int
    func activateStuck(_ key: ReferenceKey) -> StuckProjectileUse?
    func stuckActivation(_ key: ReferenceKey) -> ProjectileActivation?
    /// The launch direction of an NPC's aimed spell; nil keeps the caster's own aim.
    func npcSpellAim(_ aim: NPCSpellAim) -> SIMD3<Float>?
    /// Replaces the `PGRE` trap runes of `cell`.
    func loadPlacedRunes(_ runes: [PlacedRuneSpec], in cell: CellSceneLocation)
}
