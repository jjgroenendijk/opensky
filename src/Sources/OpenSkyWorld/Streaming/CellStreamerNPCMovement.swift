// Cell-streamer integration for NPC locomotion. Navigation,
// collision, terrain, triggers, and residency already meet here.

public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyNavigation
public import OpenSkyPhysics
public import OpenSkyPlayer
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

public struct CellStreamerNPCMovementState {
    /// Rises on every write that can move an actor. The other members hold no pose.
    private(set) var poseRevision: UInt64 = 0
    var runtime = NPCMovementRuntime() {
        didSet { poseRevision &+= 1 }
    }

    public var swimBreadcrumbs = SwimBreadcrumbs()
    /// The front/back tilt a graph event switched on or off, over the race flag.
    var characterPitch: [ReferenceKey: Bool] = [:]
    var configuration = PlayerMovementConfiguration.synthetic
    var onPersist: ((NPCMovementPersistence) -> Void)?
    var onDrive: ((NPCLocomotionDriveUpdate) -> Void)?
    var onPosesChanged: (([UInt32: float4x4]) -> Void)?
    var onDoorCrossing: ((ReferenceKey, FormID) -> Void)?
    var onLanding: ((ReferenceKey, WalkLanding) -> Void)?
    /// An actor walked into another cell. Called after its rest write.
    var onCellHandoff: ((NPCMovementPersistence) -> Void)?
    /// The player and the standing actors walkers steer around.
    var standingActors: (() -> [NPCNeighbour])?
    var waterPushRace: ((ReferenceKey) -> WaterPushRace)?
    /// Every loaded actor but the player, for the trigger test.
    var triggerActors: (() -> [TriggerActorPose])?
    /// False for an actor no character pushes (race `DATA` flag `0x400`); nil pushes all.
    var isPushable: ((ReferenceKey) -> Bool)?
    /// True for an actor on the proxy controller (race `DATA` flag `0x1000000`).
    var usesProxyController: ((ReferenceKey) -> Bool)?
    /// True for an actor that steers by velocity obstacles (race flags 2 `0x1`).
    var usesVelocityObstacles: ((ReferenceKey) -> Bool)?
    /// True while the actor detects the player.
    var detectsPlayer: ((ReferenceKey) -> Bool)?
    /// The start-moving animations a walker may play at the start of a path.
    var startMoves: NPCStartMoveHooks?
    /// The game's `bUseVelocityObstacles` switch.
    var velocityObstaclesEnabled = true
    /// The path failures at one spot, and the moves along a fallback path.
    let pathFailures = NPCPathFailureLedger()
    /// A walker pushed the player, units per second on the ground plane.
    var onPlayerPushed: ((SIMD2<Float>) -> Void)?
    /// The half size of an actor's skeleton bound (`BBX`), once it has loaded.
    public var bodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)?
    /// The actor's height times its race's height; nil counts as 1.
    public var heightScale: ((ReferenceKey) -> Float)?
    /// Which parts of the actor's shape grow with its scale; nil counts as a creature.
    public var bodySizing: ((ReferenceKey) -> ActorBodySizing)?
    /// The actor's race cannot move; nil counts as false.
    public var isImmobile: ((ReferenceKey) -> Bool)?
    /// The actor's race never opens doors; nil counts as false.
    public var neverOpensDoors: ((ReferenceKey) -> Bool)?
    /// The actor's race avoids roads; nil counts as false.
    public var avoidsRoads: ((ReferenceKey) -> Bool)?
    /// Which water triangles the actor's paths enter; nil lets them enter any.
    public var water: ((ReferenceKey) -> NavigationWaterAccess)?
    /// The doors among the given ones that the actor's door check refuses; nil refuses none.
    public var doorRules: ((ReferenceKey, [FormID], Bool) -> NavigationDoorRules)?
    /// Uses a door for a walker; nil leaves every door as it is.
    var useDoor: ((ReferenceKey, FormID) -> Void)?
    /// The trips through load doors. Without hooks a walker goes through at once.
    let doorTrips = NPCDoorTrips()
    var doorTripHooks: NPCDoorTripHooks?
    /// The race's angular tolerance in degrees; nil keeps the default.
    public var angularTolerance: ((ReferenceKey) -> Float?)?
    var movementSpeeds: ((ReferenceKey) -> ActorMovementSpeeds)?
    /// The actors a ragdoll moved since their last write.
    var movingBodies: Set<ReferenceKey> = []
    /// Rest writes no resident build has drawn yet, oldest first, per actor.
    var unbakedRests: [ReferenceKey: [NPCUnbakedRest]] = [:]
    /// The rest write in progress, so its store mutation rebuilds no cell.
    var recordingRest: NPCMovementPersistence?
    /// Rest writes held while the runtime mutates. A listener that starts the next
    /// move would else write into a runtime copy that the mutation then overwrites.
    public var heldRests: [NPCMovementPersistence]?
    /// Where a vehicle carries each actor riding one this frame.
    public var carried: [ReferenceKey: ReferenceTransformOverride] = [:] {
        didSet { poseRevision &+= 1 }
    }

    /// The live pose of each vehicle follower, which its collision moves to.
    public var vehiclePoses: [FormID: float4x4] = [:]
    /// The objects a script moves, whose keyframed collision follows them.
    var scriptedMoves: [FormID: ScriptedCollisionMove] = [:]
    /// The carriers and riders of every vehicle link. Their own walks do not collide
    /// with a vehicle's collision, so a horse is not blocked by the cart it pulls.
    public var vehicleLinkedActors: [ReferenceKey: Set<UInt32>] = [:]
}

/// One NPC pose written to the store and drawn through a delta until the cell
/// that draws the actor is built from a snapshot that holds it.
struct NPCUnbakedRest {
    let sequence: UInt64
    let placement: PlacedReference.Placement
    let drawingCell: CellSceneLocation
}

extension CellStreamer.ActorSteps {
    public var npcMovement: NPCMovementRuntime {
        get { streamer.npcMovementState.runtime }
        nonmutating set { streamer.npcMovementState.runtime = newValue }
    }

    public var npcMovementConfiguration: PlayerMovementConfiguration {
        get { streamer.npcMovementState.configuration }
        nonmutating set { streamer.npcMovementState.configuration = newValue }
    }

    public var onNPCMovementPersist: ((NPCMovementPersistence) -> Void)? {
        get { streamer.npcMovementState.onPersist }
        nonmutating set { streamer.npcMovementState.onPersist = newValue }
    }

    public var onNPCLocomotionDrive: ((NPCLocomotionDriveUpdate) -> Void)? {
        get { streamer.npcMovementState.onDrive }
        nonmutating set { streamer.npcMovementState.onDrive = newValue }
    }

    public var onNPCPosesChanged: (([UInt32: float4x4]) -> Void)? {
        get { streamer.npcMovementState.onPosesChanged }
        nonmutating set { streamer.npcMovementState.onPosesChanged = newValue }
    }

    public var onNPCDoorCrossing: ((ReferenceKey, FormID) -> Void)? {
        get { streamer.npcMovementState.onDoorCrossing }
        nonmutating set { streamer.npcMovementState.onDoorCrossing = newValue }
    }

    public var onNPCLanding: ((ReferenceKey, WalkLanding) -> Void)? {
        get { streamer.npcMovementState.onLanding }
        nonmutating set { streamer.npcMovementState.onLanding = newValue }
    }

    public var onNPCCellHandoff: ((NPCMovementPersistence) -> Void)? {
        get { streamer.npcMovementState.onCellHandoff }
        nonmutating set { streamer.npcMovementState.onCellHandoff = newValue }
    }

    public var npcStandingActors: (() -> [NPCNeighbour])? {
        get { streamer.npcMovementState.standingActors }
        nonmutating set { streamer.npcMovementState.standingActors = newValue }
    }

    public var npcMovementSpeeds: ((ReferenceKey) -> ActorMovementSpeeds)? {
        get { streamer.npcMovementState.movementSpeeds }
        nonmutating set { streamer.npcMovementState.movementSpeeds = newValue }
    }

    /// The tilt an actor of a tilting race takes at once after a teleport to `position`
    /// with `heading`: the navmesh triangle under it, by the upright-body rule
    /// (docs/skyrim/actors/actor-tilt.md#other-sources-of-the-target).
    public func navmeshTilt(
        of actor: ReferenceKey, at position: SIMD3<Float>, heading: Float
    ) -> SIMD2<Float> {
        let speeds = npcMovementSpeeds?(actor) ?? ActorMovementSpeeds()
        guard
            speeds.tiltsFrontBack || speeds.tiltsLeftRight,
            let normal = streamer.navigation.groundNormal(under: position)
        else { return .zero }
        let tilt = GroundTilt.target(
            normal: normal, yaw: NPCYawMath.yaw(fromHeading: heading),
            frontBack: speeds.tiltsFrontBack, leftRight: speeds.tiltsLeftRight
        )
        return SIMD2(tilt.pitch, tilt.roll)
    }

    public func skeletonHalfExtents(of actor: ReferenceKey) -> SIMD3<Float>? {
        streamer.npcMovementState.bodyHalfExtents?(actor)
    }

    public var npcBodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)? {
        get { streamer.npcMovementState.bodyHalfExtents }
        nonmutating set { streamer.npcMovementState.bodyHalfExtents = newValue }
    }

    public var npcHeightScale: ((ReferenceKey) -> Float)? {
        get { streamer.npcMovementState.heightScale }
        nonmutating set { streamer.npcMovementState.heightScale = newValue }
    }

    public var npcBodySizing: ((ReferenceKey) -> ActorBodySizing)? {
        get { streamer.npcMovementState.bodySizing }
        nonmutating set { streamer.npcMovementState.bodySizing = newValue }
    }

    public var npcAngularTolerance: ((ReferenceKey) -> Float?)? {
        get { streamer.npcMovementState.angularTolerance }
        nonmutating set { streamer.npcMovementState.angularTolerance = newValue }
    }

    public var npcIsImmobile: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.isImmobile }
        nonmutating set { streamer.npcMovementState.isImmobile = newValue }
    }

    public var npcNeverOpensDoors: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.neverOpensDoors }
        nonmutating set { streamer.npcMovementState.neverOpensDoors = newValue }
    }

    public var npcAvoidsRoads: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.avoidsRoads }
        nonmutating set { streamer.npcMovementState.avoidsRoads = newValue }
    }

    public var npcWater: ((ReferenceKey) -> NavigationWaterAccess)? {
        get { streamer.npcMovementState.water }
        nonmutating set { streamer.npcMovementState.water = newValue }
    }

    public var npcDoorRules: ((ReferenceKey, [FormID], Bool) -> NavigationDoorRules)? {
        get { streamer.npcMovementState.doorRules }
        nonmutating set { streamer.npcMovementState.doorRules = newValue }
    }

    /// Every loaded actor but the player, each tested against the trigger volumes by its
    /// own body (docs/skyrim/physics/trigger-volumes.md#the-games-test).
    public var npcTriggerActors: (() -> [TriggerActorPose])? {
        get { streamer.npcMovementState.triggerActors }
        nonmutating set { streamer.npcMovementState.triggerActors = newValue }
    }

    /// The race facts that decide how a current pushes a walking NPC.
    public var npcWaterPushRace: ((ReferenceKey) -> WaterPushRace)? {
        get { streamer.npcMovementState.waterPushRace }
        nonmutating set { streamer.npcMovementState.waterPushRace = newValue }
    }

    public var npcIsPushable: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.isPushable }
        nonmutating set { streamer.npcMovementState.isPushable = newValue }
    }

    public var npcUsesProxyController: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.usesProxyController }
        nonmutating set { streamer.npcMovementState.usesProxyController = newValue }
    }

    public var npcUsesVelocityObstacles: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.usesVelocityObstacles }
        nonmutating set { streamer.npcMovementState.usesVelocityObstacles = newValue }
    }

    /// The game's `bUseVelocityObstacles` switch, which the race flag needs.
    public var npcVelocityObstaclesEnabled: Bool {
        get { streamer.npcMovementState.velocityObstaclesEnabled }
        nonmutating set { streamer.npcMovementState.velocityObstaclesEnabled = newValue }
    }

    public var npcStartMoves: NPCStartMoveHooks? {
        get { streamer.npcMovementState.startMoves }
        nonmutating set { streamer.npcMovementState.startMoves = newValue }
    }

    public var npcDetectsPlayer: ((ReferenceKey) -> Bool)? {
        get { streamer.npcMovementState.detectsPlayer }
        nonmutating set { streamer.npcMovementState.detectsPlayer = newValue }
    }

    public var onPlayerPushed: ((SIMD2<Float>) -> Void)? {
        get { streamer.npcMovementState.onPlayerPushed }
        nonmutating set { streamer.npcMovementState.onPlayerPushed = newValue }
    }

    /// Lets a current carry a standing resident actor. False where no current pushes it, and
    /// when a vehicle carries it or it moves another way.
    @discardableResult
    func driftActor(_ actor: ReferenceKey, world: NPCMovementWorld) -> Bool {
        guard
            !npcMovement.isWalking(actor), !npcMovement.isSliding(actor),
            let start = slideStart(of: actor)
        else { return false }
        return npcMovement.drift(
            start, shape: movers.bodyShape(actor, scale: start.scale),
            configuration: npcMovementConfiguration, world: world
        )
    }

    /// Lets a cart shove a standing resident actor ahead of it. False when none reaches it.
    @discardableResult
    func clearVehiclePath(of actor: ReferenceKey) -> Bool {
        guard
            !npcMovement.isWalking(actor), !npcMovement.isSliding(actor),
            let start = slideStart(of: actor)
        else { return false }
        let own = streamer.npcMovementState.vehicleLinkedActors[actor] ?? []
        return npcMovement.makeWay(
            start, shape: movers.bodyShape(actor, scale: start.scale),
            configuration: npcMovementConfiguration
        ) { streamer.collision.vehicleCollisionCandidates(overlapping: $0, excluding: own) }
    }

    /// Where a resident actor starts a slide, or nil when a vehicle carries it.
    private func slideStart(of actor: ReferenceKey) -> NPCFaceStart? {
        guard
            streamer.npcMovementState.carried[actor] == nil,
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else { return nil }
        bindNPCMovementCallbacks()
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        return NPCFaceStart(
            actor: actor, formID: entry.formID, placement: standing.placement,
            scale: standing.scale, tilt: standing.tilt, target: standing.position
        )
    }

    /// Hands on another character's push, as `knockActor` hands on a knock.
    @discardableResult
    public func pushActor(_ actor: ReferenceKey, velocity: SIMD2<Float>) -> Bool {
        guard let start = slideStart(of: actor) else { return false }
        return npcMovement.push(
            start,
            velocity: velocity,
            configuration: npcMovementConfiguration
        )
    }

    /// A move with `staticVia` walks a smoothed curve through those points to `point`,
    /// with full collision and no navmesh path. `walkRunBlend` sets a speed from walk to run.
    @discardableResult
    public func moveActor(
        _ actor: ReferenceKey, to point: SIMD3<Float>, staticVia: [SIMD3<Float>]? = nil,
        gait: LocomotionGait? = nil, runSlowdown: FollowSettings? = nil,
        walkRunBlend: Float? = nil, targetSpace: NavigationTargetSpace? = nil,
        isCombat: Bool = false,
        endTolerance: Float? = nil,
        goalRadius: PackageGoalRadius? = nil,
        asksFacing: Bool = false, limits: WalkLimits = WalkLimits()
    ) -> NPCMoveCommandResult {
        movers.moveActor(
            actor, to: point, staticVia: staticVia, gait: gait, runSlowdown: runSlowdown,
            walkRunBlend: walkRunBlend, targetSpace: targetSpace, isCombat: isCombat,
            endTolerance: endTolerance, goalRadius: goalRadius,
            asksFacing: asksFacing, limits: limits
        )
    }

    /// Stops one actor where it stands, through the movement authority.
    /// - Returns: true when there was a live mover to stop.
    @discardableResult
    public func stopActor(_ actor: ReferenceKey) -> Bool {
        bindNPCMovementCallbacks()
        return movers.holdingRests { npcMovement.stop(actor) }
    }

    /// Moves a still actor's rest to where a vehicle let it off. The vehicle carries it no more.
    public func restActor(_ actor: ReferenceKey, at transform: ReferenceTransformOverride) {
        streamer.npcMovementState.carried[actor] = nil
        npcMovement.rest(actor, at: transform)
        // An actor that never walked, such as one seated as its cell loads, has no pose to move.
        if npcMovement.transform(for: actor) == nil {
            placeStandingActor(actor, at: transform)
        }
    }

    /// Turns a resident actor towards a world point.
    ///
    /// Reads the same placement `moveActor` reads and prefers the movement
    /// runtime's own transform over the authored one, so an actor that walked
    /// somewhere turns where it now stands rather than where its ACHR was
    /// authored.
    @discardableResult
    public func faceActor(
        _ actor: ReferenceKey, towards point: SIMD3<Float>, toleranceDegrees: Float? = nil
    ) -> Bool {
        // A vehicle owns a rider's pose; the rider's seat idle sets where it looks.
        guard
            streamer.npcMovementState.carried[actor] == nil,
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else {
            return false
        }
        bindNPCMovementCallbacks()
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        var start = NPCFaceStart(
            actor: actor,
            formID: entry.formID,
            placement: standing.placement,
            scale: standing.scale,
            tilt: standing.tilt,
            target: point
        )
        if
            let degrees = toleranceDegrees ?? streamer.npcMovementState.angularTolerance?(actor),
            degrees > 0
        {
            start.angularTolerance = MatrixMath.radians(fromDegrees: degrees)
        }
        npcMovement.face(start)
        onNPCPosesChanged?(npcMovement.instanceDeltas())
        return true
    }

    /// Moves a standing actor on the ground and turns its heading, as its graph's root
    /// motion does. A walking, turning, carried, or knocked actor keeps its own driver.
    public func moveStandingActor(
        _ actor: ReferenceKey, by displacement: SIMD2<Float>, turning headingTurn: Float
    ) {
        guard npcMovement.facing(for: actor) == nil else { return }
        placeStandingActor(actor) { standing in
            var position = standing.position
            position.x += displacement.x
            position.y += displacement.y
            var rotation = standing.rotation
            rotation.z += headingTurn
            return ReferenceTransformOverride(
                position: position, rotation: rotation, scale: standing.scale,
                tilt: standing.tilt
            )
        }
    }

    /// Adds `turn` to a standing actor's tilt pitch and roll, as a paired clip does. With
    /// `clearingUnflagged`, each axis its race does not tilt becomes 0, as at a pair's end
    /// (docs/skyrim/actors/actor-tilt.md#when-the-tilt-is-reset).
    public func adjustTilt(
        of actor: ReferenceKey, adding turn: SIMD2<Float>, clearingUnflagged: Bool
    ) {
        let speeds = npcMovementSpeeds?(actor) ?? ActorMovementSpeeds()
        placeStandingActor(actor) { standing in
            var tilt = standing.tilt + turn
            if clearingUnflagged {
                tilt.x = speeds.tiltsFrontBack ? tilt.x : 0
                tilt.y = speeds.tiltsLeftRight ? tilt.y : 0
            }
            return ReferenceTransformOverride(
                position: standing.position, rotation: standing.rotation, scale: standing.scale,
                tilt: tilt
            )
        }
    }

    /// The pitch event's switch: off also sets the pitch to 0 and leaves the roll.
    public func setCharacterPitch(_ enabled: Bool, of actor: ReferenceKey) {
        streamer.npcMovementState.characterPitch[actor] = enabled
        guard !enabled else { return }
        streamer.npcMovementState.runtime.clearPitch(of: actor)
        placeStandingActor(actor) { standing in
            ReferenceTransformOverride(
                position: standing.position, rotation: standing.rotation, scale: standing.scale,
                tilt: SIMD2(0, standing.tilt.y)
            )
        }
    }

    public func characterPitch(of actor: ReferenceKey) -> Bool? {
        streamer.npcMovementState.characterPitch[actor]
    }

    /// Puts a standing actor at `transform`, as `TetherToHorse` puts the horse ahead of its
    /// cart. A walking, carried, or knocked actor keeps its own driver.
    public func placeStandingActor(
        _ actor: ReferenceKey,
        at transform: ReferenceTransformOverride
    ) {
        placeStandingActor(actor) { _ in transform }
    }

    private func placeStandingActor(
        _ actor: ReferenceKey,
        moved: (ReferenceTransformOverride) -> ReferenceTransformOverride
    ) {
        guard
            streamer.npcMovementState.carried[actor] == nil, !npcMovement.isWalking(actor),
            !npcMovement.isSliding(actor),
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else { return }
        bindNPCMovementCallbacks()
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        let target = moved(standing)
        npcMovement.place(
            NPCFaceStart(
                actor: actor, formID: entry.formID, placement: standing.placement,
                scale: standing.scale, tilt: standing.tilt, target: target.position
            ),
            at: target
        )
        onNPCPosesChanged?(npcMovement.instanceDeltas())
    }

    /// Where the player swims, so a follower can swim after it off the navmesh.
    public func recordPlayerSwim(at feet: SIMD3<Float>, isSwimming: Bool) {
        streamer.npcMovementState.swimBreadcrumbs.record(feet, isSwimming: isSwimming)
    }

    public func isActorWalking(_ actor: ReferenceKey) -> Bool {
        npcMovement.isWalking(actor)
    }

    /// Turns a standing actor to a heading (`angleZ`) and returns the turn still left. A
    /// walking actor turns once it stops, so it reports the whole turn. Nil when it cannot turn.
    public func turnActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float
    ) -> Float? {
        guard
            streamer.npcMovementState.carried[actor] == nil,
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else { return nil }
        guard !npcMovement.isWalking(actor) else { return .pi }
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        let remaining = NPCYawMath.shortestTurn(from: standing.rotation.z, to: heading)
        guard abs(remaining) > tolerance else {
            releaseActorFacing(actor)
            return remaining
        }
        let ahead = SIMD3(sin(heading), cos(heading), 0) * 100
        faceActor(actor, towards: standing.position + ahead, toleranceDegrees: nil)
        return remaining
    }

    /// Releases a facing hold, leaving the actor where it now stands.
    /// - Returns: true when there was a hold to release.
    @discardableResult
    public func releaseActorFacing(_ actor: ReferenceKey) -> Bool {
        bindNPCMovementCallbacks()
        let released = npcMovement.releaseFacing(actor)
        if released {
            onNPCPosesChanged?(npcMovement.instanceDeltas())
        }
        return released
    }

    /// Pushes a resident actor at `velocity`, units per second. False when it is not
    /// resident, a vehicle carries it, or the player rides it.
    @discardableResult
    public func knockActor(_ actor: ReferenceKey, velocity: SIMD3<Float>) -> Bool {
        guard let start = slideStart(of: actor) else { return false }
        let knocked = npcMovement.knock(
            start,
            velocity: velocity,
            configuration: npcMovementConfiguration
        )
        onNPCPosesChanged?(npcMovement.instanceDeltas())
        return knocked
    }

    public func npcMovementReadouts() -> [NPCMovementReadout] {
        let ledger = streamer.npcMovementState.pathFailures
        return npcMovement.readouts().map { readout in
            var readout = readout
            readout.pathFailures = ledger.failures(of: readout.actor)?.count ?? 0
            readout.fallback = ledger.moves[readout.actor]?.point
            return readout
        }
    }

    /// The actor's live pose: where its vehicle carries it, else where it walks.
    public func npcTransform(for actor: ReferenceKey) -> ReferenceTransformOverride? {
        streamer.npcMovementState.carried[actor] ?? npcMovement.transform(for: actor)
    }

    /// Writes all active actors once immediately before a save snapshot.
    public func persistNPCMovementForSave() {
        movers.holdingRests { npcMovement.persistForSave() }
        persistMovingBodies()
        movers.persistPathFallbacks()
    }

    /// A load or a new game replaced the world state: every actor stands where that puts it.
    public func dropNPCMovement() {
        npcMovement.dropAll()
        streamer.npcMovementState.movingBodies = []
        streamer.npcMovementState.unbakedRests = [:]
        onNPCPosesChanged?(npcMovement.instanceDeltas())
    }

    func advanceNPCMovement(frameTime: Float) {
        movers.advanceNPCMovement(frameTime: frameTime)
    }

    func noteNPCRestMutation(sequence: UInt64) -> Bool {
        movers.noteNPCRestMutation(sequence: sequence)
    }

    public func bindNPCMovementCallbacks() {
        movers.bindNPCMovementCallbacks()
    }

    var movers: CellNPCMovers {
        CellNPCMovers(streamer: streamer)
    }
}
