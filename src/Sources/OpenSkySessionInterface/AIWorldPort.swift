public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
public import OpenSkyScriptingInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the world adapters use of `AIWorldAdapter`.
public protocol AIWorldPort: AnyObject, PapyrusFurnitureBridge {
    func activate(_ target: ReferenceKey, by actor: ReferenceKey) -> PackageActionResult
    func furnitureActorHasKeyword(_ actor: ReferenceKey, _ keyword: FormID) -> Bool
    func furnitureActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>?
    func furnitureSeats(of furniture: ReferenceKey) -> [FurnitureSeat]?
    func isAIDisabled(_ actor: ReferenceKey) -> Bool
    /// Whether a quest alias takes a dead or deleted actor because it is due to respawn.
    /// `asListEntry` asks by the rule for an entry of a location's ref type list.
    func isDueToRespawn(_ actor: ReferenceKey, asListEntry: Bool) -> Bool
    func isWithin(_ location: Package.Location, actor: ReferenceKey) -> Bool
    /// Where the body points of a loaded actor or the player are now.
    func bodyPoints(of actor: ReferenceKey) -> ActorBodyPoints?
    /// Whether nothing solid stands between the eyes of `observer` and one body point of
    /// `target`.
    func hasClearLine(from observer: ReferenceKey, toBodyOf target: ReferenceKey) -> Bool
    /// Where `shooter` aims a shot or an aimed spell at the actor `target`: low for a large
    /// blast. Nil when `target` is not loaded.
    func combatAimPoint(
        at target: ReferenceKey, by shooter: ReferenceKey, aimsLow: Bool
    ) -> SIMD3<Float>?
    /// The ways from that point to the other body points the noise of the aim may take. Empty
    /// without a clear line to it.
    func combatAimDrifts(at target: ReferenceKey, by shooter: ReferenceKey) -> [SIMD3<Float>]
    /// Whether `actor` stands in the dark, where a fighter lights a torch.
    func combatIsDark(for actor: ReferenceKey) -> Bool
    /// Where a Shout package aims at `target`, an actor or any other reference.
    func shoutAimPoint(of target: ReferenceKey) -> SIMD3<Float>?
    /// What `GetLightLevel` returns for `actor`.
    func scriptLightLevel(of actor: ReferenceKey) -> Float
    func movePackageActor(_ move: PackageMove) -> PackageMoveResult
    func packageActorActivity(_ actor: ReferenceKey) -> PackageActorActivity
    func packageActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>?
    func packageConditionContext(clock: GameClock) -> ConditionContext
    func perceptionHasLineOfSight(from origin: SIMD3<Float>, to destination: SIMD3<Float>) -> Bool
    func stopPackageActor(_ actor: ReferenceKey)
}
