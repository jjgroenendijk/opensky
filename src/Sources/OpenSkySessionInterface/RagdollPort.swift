public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyPhysics

/// What the world adapters use of `RagdollCoordinator`.
public protocol RagdollPort: AnyObject {
    func advancePlayerDeath(by delta: Float, health: PlayerHealthSample) -> [PlayerDeathCommand]
    associatedtype KnockdownTracker: KnockdownTrackerPort
    associatedtype PlayerDeath: PlayerDeathPort
    associatedtype RagdollRuntime: RagdollRuntimePort
    func advance(events: [String], controls: RagdollGraphControls, delta: Float) -> [RagdollCommand]
    var deathSettings: DeathSettings { get }
    /// An event the graph of an NPC fired.
    func hearGraphEvent(_ event: String, from key: ReferenceKey)
    /// True while `key`, an essential or protected actor, is down instead of dying.
    func isDownedEssential(_ key: ReferenceKey) -> Bool
    /// True while `key` is down or in plain bleedout.
    func isBleedingOut(_ key: ReferenceKey) -> Bool
    /// One step of the health that comes back to an actor that is down.
    func recoverHealth(of key: ReferenceKey, delta: Float, isHeld: Bool)
    /// The ragdoll the actor's skeleton carries, while the actor is loaded.
    func ragdollDefinition(of key: ReferenceKey) -> RagdollDefinition?
    @discardableResult func dismember(_ key: ReferenceKey) -> Bool
    @discardableResult func decapitate(_ key: ReferenceKey) -> Bool
    /// The skeleton node of the hit body of `key` closest to `point`, then that node's
    /// parents up to the root. Empty when the actor has no hit bodies.
    func closestHitNodes(of key: ReferenceKey, to point: SIMD3<Float>) -> [String]
    /// The first body of `key` on `line`: its own, a held weapon's, or its shield's.
    func bodyStrike(on key: ReferenceKey, along line: RaySegment) -> ActorBodyStrike?
    /// Notes a kill of an actor whose death is held, for the end of the hold. False when
    /// nothing holds the death.
    func tryHeldDeath(of key: ReferenceKey) -> Bool
    func dropPlayerBody()
    /// Raises a corpse with its get-up clip; `risen` runs when it may live. False when no
    /// clip can play.
    func raiseCorpse(_ key: ReferenceKey, risen: @escaping () -> Void) -> Bool
    /// Whether the corpse plays its get-up and still counts as dead.
    func isRising(_ key: ReferenceKey) -> Bool
    func finishRise(of key: ReferenceKey)
    func cancelRise(of key: ReferenceKey)
    @discardableResult func knockDown(
        _ key: ReferenceKey,
        from source: SIMD3<Float>,
        magnitude: Float,
        downTime: Float
    ) -> Bool
    /// A living actor falls from its pose with no push. False when it cannot.
    @discardableResult func collapse(_ key: ReferenceKey, downTime: Float) -> Bool
    var knockdowns: KnockdownTracker { get }
    /// The hit that just landed on `key`, for the death it causes.
    func lastHit(on key: ReferenceKey) -> CombatHitRecord?
    func noteHit(_ hit: CombatHitRecord, on key: ReferenceKey)
    var playerDeath: PlayerDeath { get set }
    func publishPoses() -> [RagdollCommand]
    func resetForLoad()
    /// Puts the time until each waiting `OnDeath` in the world state, for a save.
    func storeDyingTimes()
    /// Puts the bodies of each loaded corpse in the world state, for a save.
    func storeRagdolls()
    /// Keeps the time of each corpse that gets up now.
    func storeCorpseRises()
    var runtime: RagdollRuntime? { get }
    @discardableResult func searchCorpse(_ key: ReferenceKey) -> Bool
    @discardableResult func searchNearestCorpse() -> Bool
    /// The container menu opened or closed on `key`, for a corpse's loot sounds.
    func containerMenu(on key: ReferenceKey, closing: Bool)
    var severedHeads: [ReferenceKey: SeveredHead] { get }
}
