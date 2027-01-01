public import OpenSkyBehavior
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyWorldState
import simd

/// How the fighters move and look, what their graphs and bodies do, and the world they
/// strike. `CombatWorld.movement` answers it.
public protocol CombatActorMotion: StuckArrowWorld {
    /// The cell `key` stands in, where its arrows stick. Nil outside a streamed world.
    func cellLocation(of key: ReferenceKey) -> CellSceneLocation?
    /// A landed health hit, kept for the death effects of the actor it may kill.
    func recordHealthHit(_ hit: CombatHitRecord, on key: ReferenceKey)
    @discardableResult
    func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool
    /// The same with a pace; nil picks the gait by the length of each leg.
    @discardableResult
    func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?) -> Bool
    /// The same, refused when the path ends further than `tolerance` from `point`.
    @discardableResult
    func moveActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within tolerance: Float
    ) -> Bool
    /// The point `key`'s walk heads for now, or nil when it does not walk.
    func pathPoint(of key: ReferenceKey) -> SIMD3<Float>?
    /// The points `key`'s walk still passes. Empty when it does not walk.
    func pathAhead(of key: ReferenceKey) -> [SIMD3<Float>]
    /// The run speeds of `key` to its sides before its reference scale, or nil when unknown.
    func sideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds?
    /// The objects that may explode soon.
    func objectThreats() -> [DangerThreat]
    /// Where a combat path from `key` to `point` would end, or nil without one.
    func pathEnd(of key: ReferenceKey, to point: SIMD3<Float>) -> SIMD3<Float>?
    /// Whether a navmesh triangle holds `key`'s place.
    func standsOnNavmesh(_ key: ReferenceKey) -> Bool
    /// Starts a walk of the movement loop. False when no path reaches its goal.
    func walkActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool
    func straightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> CombatStraightWay
    /// Where a body of `radius` gets on its straight way over the navmesh, or nil without one.
    func straightPlace(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> SIMD3<Float>?
    /// How fast `key` can turn on the spot, in radians a second.
    func turnSpeed(of key: ReferenceKey) -> Float
    /// How the body of `key` moves now, and the path or flight curve it follows.
    func targetMotion(of key: ReferenceKey) -> TargetMotion
    /// The index of the place in `goals` that a path of `key` reaches first.
    func firstReached(of key: ReferenceKey, among goals: [SIMD3<Float>]) -> Int?
    /// The first navmesh spot on the cheapest way that passes `search` and `accepts`.
    func spot(
        for key: ReferenceKey, _ search: CombatSpotSearch, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>?
    /// Keeps the face of a walking `key` on `point`, or with nil on its way.
    func faceWalk(of key: ReferenceKey, on point: SIMD3<Float>?)
    /// Whether the movement type of `key` can walk and run to both sides.
    func movesSideways(_ key: ReferenceKey) -> Bool
    /// Gives the walk `key` already has to `point` a new pace. False when no such walk runs.
    @discardableResult
    func repaceActor(_ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace) -> Bool
    /// The walk and run speed of `key` before its reference scale, or nil when unknown.
    func walkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds?
    /// How fast `key` moves over the ground now, in units a second.
    func presentSpeed(of key: ReferenceKey) -> Float
    /// Turns `key` in place to face `point`.
    func faceActor(_ key: ReferenceKey, toward point: SIMD3<Float>)
    /// Turns `key` in place to `heading` outside a fight.
    func turnActor(_ key: ReferenceKey, toHeading heading: Float, as turn: CombatTurn)
    /// Holds `key`'s head on the `target` it warns, or with `seconds` lets go after them:
    /// the target then gives way to any other look target.
    func lookActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?)
    func stopActor(_ key: ReferenceKey)
    func resumePackage(for key: ReferenceKey)
    /// The graph event the idle tree picks for the action `name` of `key`, or nil when no
    /// idle fits.
    func actionEvent(_ name: String, of key: ReferenceKey) -> String?
    /// Raises `name` on the player's behavior graph. Returns true when the
    /// graph declares the event.
    @discardableResult
    func raisePlayerGraphEvent(_ name: String) -> Bool
    func writePlayerGraphVariable(_ value: BehaviorVariableValue, named name: String)
    /// Raises `name` on an NPC's running graph. False when it runs none or lacks the event.
    @discardableResult
    func raiseActorGraphEvent(_ name: String, on key: ReferenceKey) -> Bool
    /// One variable of the running graph of `key`, the player included, or nil when it runs
    /// none or lacks the name.
    func actorGraphVariable(named name: String, on key: ReferenceKey) -> BehaviorVariableValue?
    /// Seconds from `event` to `mark` in the clip that the running graph of `key` would start.
    func graphSeconds(until mark: String, after event: String, on key: ReferenceKey) -> Float?
    /// Whether the graph took a transition on the event it was sent last; nil until its next
    /// update.
    func actorGraphHandled(_ event: String, on key: ReferenceKey) -> Bool?
    func writeActorGraphVariable(
        _ value: BehaviorVariableValue, named name: String, on key: ReferenceKey
    )
    func sweep(_ query: ShapeSweepQuery) -> ShapeSweepHit?
    /// The same with the land and every loose body, on the Havok layers `layers` only.
    func sweep(_ query: ShapeSweepQuery, meeting layers: Set<UInt8>?) -> ShapeSweepHit?
    /// Where a ray first meets the land, which the static sweep does not hold.
    func groundHit(
        from point: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float
    ) -> TerrainRayHit?
    func residentCells() -> Set<CellSceneLocation>
    /// Spawns an arrow, which stays where it is unless it is loose. Nil when the store
    /// refused it.
    func spawn(
        _ reference: ReferenceSpawnState, in location: CellSceneLocation, isLoose: Bool
    ) -> ReferenceKey?
    func throwSpawned(_ key: ReferenceKey, velocity: SIMD3<Float>) -> ThrownArrowState
    /// What a swing first meets: statics, the land, and every loose body.
    func strikeSurface(_ query: ShapeSweepQuery) -> ShapeSweepHit?
    /// Sends the object of `hit` its `OnHit` event. A movable one takes the attacker as the
    /// actor responsible for it.
    func objectWasHit(_ hit: ScriptHitEvent)
    func isGhost(_ key: ReferenceKey) -> Bool
    /// Deals `amount` of hit damage to a destructible object. False when it is not one.
    @discardableResult
    func damageDestructible(
        _ object: ReferenceKey, amount: Float, by attacker: ReferenceKey?
    ) -> Bool
    /// The key of the resident placed object `reference`, or nil.
    func destructibleKey(reference: FormID) -> ReferenceKey?
    /// Ragdoll and dynamic-body counts. The projectile fields stay zero.
    var bodyTransients: CombatTransientCounts { get }
    /// Trims ragdolls and awake bodies, and returns how many of each went.
    func trimBodyTransients(to limits: CombatTransientLimits) -> CombatTransientCounts
    /// True while `key`'s current AI package has the Ignore Combat flag.
    func packageIgnoresCombat(_ key: ReferenceKey) -> Bool
    /// True while a script keeps `key`'s AI turned off.
    func isAIDisabled(_ key: ReferenceKey) -> Bool
    /// Whether the loaded scene counts as complex (docs/skyrim/ai/detection-schedule.md).
    var isSceneComplex: Bool { get }
    /// The area `key`'s AI package keeps it in during a fight.
    func packageHoldPlace(of key: ReferenceKey) -> CombatHoldPlace?
    /// The actors whose AI package holds the weapon drawn now.
    func packageWeaponDrawnActors() -> Set<ReferenceKey>
    /// True while `key` lies knocked down or gets up.
    func isKnockedDown(_ key: ReferenceKey) -> Bool
    /// True while `key`'s body is a ragdoll.
    func isRagdolling(_ key: ReferenceKey) -> Bool
}

extension CombatActorMotion {
    @discardableResult
    public func raiseActorGraphEvent(_: String, on _: ReferenceKey) -> Bool {
        false
    }

    public func writeActorGraphVariable(
        _: BehaviorVariableValue, named _: String, on _: ReferenceKey
    ) {}

    @discardableResult
    public func moveActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace _: CombatPace?
    ) -> Bool {
        moveActor(key, to: point)
    }

    @discardableResult
    public func moveActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within _: Float
    ) -> Bool {
        moveActor(key, to: point, pace: pace)
    }

    public func pathPoint(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    public func pathAhead(of _: ReferenceKey) -> [SIMD3<Float>] {
        []
    }

    public func sideRunSpeeds(of _: ReferenceKey) -> CombatSideSpeeds? {
        nil
    }

    public func objectThreats() -> [DangerThreat] {
        []
    }

    public func pathEnd(of _: ReferenceKey, to _: SIMD3<Float>) -> SIMD3<Float>? {
        nil
    }

    public func actionEvent(_: String, of _: ReferenceKey) -> String? {
        nil
    }

    public func standsOnNavmesh(_: ReferenceKey) -> Bool {
        true
    }

    public func walkActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool {
        moveActor(key, to: walk.goal, pace: walk.pace, within: walk.tolerance)
    }

    public func straightWay(
        from _: SIMD3<Float>, to _: SIMD3<Float>, radius _: Float
    ) -> CombatStraightWay {
        .free
    }

    public func straightPlace(
        from _: SIMD3<Float>, to _: SIMD3<Float>, radius _: Float
    ) -> SIMD3<Float>? {
        nil
    }

    public func turnSpeed(of _: ReferenceKey) -> Float {
        0
    }

    public func targetMotion(of _: ReferenceKey) -> TargetMotion {
        TargetMotion()
    }

    public func graphSeconds(until _: String, after _: String, on _: ReferenceKey) -> Float? {
        nil
    }

    public func firstReached(of _: ReferenceKey, among _: [SIMD3<Float>]) -> Int? {
        nil
    }

    public func spot(
        for _: ReferenceKey, _: CombatSpotSearch, where _: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        nil
    }

    public func faceWalk(of _: ReferenceKey, on _: SIMD3<Float>?) {}

    public func movesSideways(_: ReferenceKey) -> Bool {
        true
    }

    public func faceActor(_: ReferenceKey, toward _: SIMD3<Float>) {}

    public func turnActor(_: ReferenceKey, toHeading _: Float, as _: CombatTurn) {}

    public func damageDestructible(
        _: ReferenceKey, amount _: Float, by _: ReferenceKey?
    ) -> Bool {
        false
    }

    public func cellLocation(of _: ReferenceKey) -> CellSceneLocation? {
        nil
    }

    public func packageIgnoresCombat(_: ReferenceKey) -> Bool {
        false
    }

    public func isAIDisabled(_: ReferenceKey) -> Bool {
        false
    }

    public var isSceneComplex: Bool {
        false
    }

    public func packageHoldPlace(of _: ReferenceKey) -> CombatHoldPlace? {
        nil
    }

    public func packageWeaponDrawnActors() -> Set<ReferenceKey> {
        []
    }

    public func isKnockedDown(_: ReferenceKey) -> Bool {
        false
    }

    public func isRagdolling(_: ReferenceKey) -> Bool {
        false
    }

    public func recordHealthHit(_: CombatHitRecord, on _: ReferenceKey) {}
}
