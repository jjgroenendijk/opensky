// The NPC movers of the resident cells: walking, facing, resting, and riding.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

/// The NPC movers of the resident cells: walking, facing, resting, and riding. Part of
/// `CellStreamerPort`.
public protocol CellStreamerActorsPort {
    associatedtype NPCMovementRuntime: NPCMovementRuntimePort
    /// The turn ends within `toleranceDegrees`; nil is 5 degrees.
    @discardableResult func faceActor(
        _ actor: ReferenceKey, towards point: SIMD3<Float>, toleranceDegrees: Float?
    ) -> Bool
    @discardableResult func knockActor(_ actor: ReferenceKey, velocity: SIMD3<Float>) -> Bool
    @discardableResult func moveActor(_ request: ActorMoveRequest) -> NPCMoveCommandResult
    /// Gives the walk that already runs to the request's point its gait, blend, and braking.
    /// False when the actor has no such walk.
    @discardableResult func repaceActor(_ request: ActorMoveRequest) -> Bool
    func moveStandingActor(
        _ actor: ReferenceKey,
        by displacement: SIMD2<Float>,
        turning headingTurn: Float
    )
    var npcBodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)? { get }
    var npcHeightScale: ((ReferenceKey) -> Float)? { get }
    var npcBodySizing: ((ReferenceKey) -> ActorBodySizing)? { get }
    var npcWaterPushRace: ((ReferenceKey) -> WaterPushRace)? { get }
    var npcMovement: NPCMovementRuntime { get }
    func npcMovementReadouts() -> [NPCMovementReadout]
    var npcMovementSpeeds: ((ReferenceKey) -> ActorMovementSpeeds)? { get }
    var npcUsesProxyController: ((ReferenceKey) -> Bool)? { get }
    /// The game's `bUseVelocityObstacles` switch.
    var npcVelocityObstaclesEnabled: Bool { get nonmutating set }
    func publishCarriedPoses(_ poses: [ReferenceKey: ReferenceTransformOverride])
    func publishVehicleLinks(_ linked: [ReferenceKey: Set<UInt32>])
    func setVehiclePose(_ pose: float4x4, for formID: FormID)
    /// The collision of a towed cart where its bodies are now.
    func setVehicleShapes(_ shapes: [StaticCollisionShape], for formID: FormID)
    func npcTransform(for actor: ReferenceKey) -> ReferenceTransformOverride?
    func persistNPCMovementForSave()
    /// A load or a new game replaced the world state: every actor stands where that puts it.
    func dropNPCMovement()
    /// The activate action of an actor reached its `ActivationDone` event.
    func noteActivationDone(_ actor: ReferenceKey)
    /// Opens a load door with its animation, for an NPC that uses it.
    func swingLoadDoor(_ door: FormID)
    func placeStandingActor(_ actor: ReferenceKey, at transform: ReferenceTransformOverride)
    /// Ends the walk of an actor that something moved, after the write of its new place.
    func placeMovedActor(_ actor: ReferenceKey, at transform: ReferenceTransformOverride)
    /// Puts an actor where the root body of its ragdoll is, and writes the place once the
    /// body rests or a save asks for it.
    func followBody(
        of actor: ReferenceKey, to position: SIMD3<Float>, heading: Float, isAtRest: Bool
    )
    /// Ends the walk of an actor that is no longer loaded, and returns where it was.
    func haltDepartedActor(_ actor: ReferenceKey) -> SIMD3<Float>?
    /// Stands an actor that is loaded again where its cell was built with it.
    func standArrivedActor(_ actor: ReferenceKey)
    @discardableResult func releaseActorFacing(_ actor: ReferenceKey) -> Bool
    @discardableResult func releaseRiddenActor(_ actor: ReferenceKey) -> Bool
    func restActor(_ actor: ReferenceKey, at transform: ReferenceTransformOverride)
    func riddenHold(of actor: ReferenceKey) -> NPCRiddenHold?
    func steerRiddenActor(
        _ actor: ReferenceKey, to feet: SIMD3<Float>, yaw: Float, flightAngles: SIMD2<Float>?
    )
    /// Leans a ridden mount that walks: its pitch and roll. The next steer draws it.
    func tiltRiddenActor(_ actor: ReferenceKey, to tilt: SIMD2<Float>)
    /// The tilt an actor of a tilting race takes at once after a teleport.
    func navmeshTilt(
        of actor: ReferenceKey, at position: SIMD3<Float>, heading: Float
    ) -> SIMD2<Float>
    /// Adds a paired clip's turn to the tilt, or clears the unflagged axes at its end.
    func setCharacterPitch(_ enabled: Bool, of actor: ReferenceKey)
    func characterPitch(of actor: ReferenceKey) -> Bool?
    /// The half size of the actor's skeleton bound (`BBX`), before scale; nil until it loads.
    func skeletonHalfExtents(of actor: ReferenceKey) -> SIMD3<Float>?
    func adjustTilt(
        of actor: ReferenceKey, adding turn: SIMD2<Float>, clearingUnflagged: Bool
    )
    /// Walks each loaded actor on along its path for `seconds`, with no collision.
    func skipNPCWalks(seconds: Float)
    /// Ends the actor's walk and stands it on the navmesh point of `query`. False when the
    /// query finds no point.
    @discardableResult func placeArrivingActor(
        _ actor: ReferenceKey, _ query: NavigationArrivalQuery, heading: Float?
    ) -> Bool
    @discardableResult func stopActor(_ actor: ReferenceKey) -> Bool
    func takeRiddenActor(_ actor: ReferenceKey) -> NPCRiddenHold?
    /// Takes a living actor that falls. Its walk waits until `raiseFallenActor`.
    func takeFallenActor(_ actor: ReferenceKey) -> NPCRiddenHold?
    func raiseFallenActor(_ actor: ReferenceKey)
    func turnActor(
        _ actor: ReferenceKey,
        toHeading heading: Float,
        within tolerance: Float,
        pace: NPCTurnPace
    ) -> Float?
    /// Whether the actor turns on the spot now.
    func isActorTurning(_ actor: ReferenceKey) -> Bool
    func isActorWalking(_ actor: ReferenceKey) -> Bool
    /// The point the actor's walk heads for now, or nil when it does not walk.
    /// The points of the actor's path that still lie ahead. Empty when it does not walk.
    func npcPathAhead(of actor: ReferenceKey) -> [SIMD3<Float>]
    func npcPathPoint(of actor: ReferenceKey) -> SIMD3<Float>?
    /// Keeps the face of a fighter that walks on `point`, or with nil lets it face its way.
    @discardableResult
    func faceNPCWalk(of actor: ReferenceKey, on point: SIMD3<Float>?) -> Bool
    /// Where a combat path from the actor to `point` would end, or nil without one.
    func npcCombatPathEnd(of actor: ReferenceKey, to point: SIMD3<Float>) -> SIMD3<Float>?
    /// How long that path is, when it ends within `tolerance` of `point`.
    func npcCombatPathLength(
        of actor: ReferenceKey, to point: SIMD3<Float>, along limits: WalkLimits,
        within tolerance: Float
    ) -> Float?
    /// Whether a navmesh triangle holds the actor's place.
    func npcStandsOnNavmesh(_ actor: ReferenceKey) -> Bool
    /// How far a body of `radius` gets on the straight line over the navmesh.
    func npcStraightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> NavigationStraightWay
    /// The index of the place in `goals` that a path of the actor reaches first.
    func npcStraightPlace(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> SIMD3<Float>?
    func npcFirstReached(
        of actor: ReferenceKey, among goals: [SIMD3<Float>], avoiding zones: [NavigationAvoidZone]
    ) -> Int?
    /// The first navmesh spot, by the cheapest way, that `accepts` takes.
    func npcFirstSpot(
        for actor: ReferenceKey, search: NavigationSpotSearch,
        where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>?
    /// The navmesh triangles that a group's search covers.
    func npcSearchTiles(in area: NavigationSearchArea) -> [NavigationSearchTile]
    /// Those of `tiles` that a member at `eye` sees, by a straight walk to each.
    func npcSeenTiles(
        of tiles: [NavigationSearchTile], by eye: NavigationSearchEye, within reach: Float
    ) -> Set<NavigationTriangleID>
    /// The navmesh point under a place, or the nearest one to it.
    func npcGround(under point: SIMD3<Float>) -> SIMD3<Float>?
    /// Whether nothing on the navmesh stops a straight walk between two places. It starts at
    /// the nearest navmesh to `start`, and the height of `end` does not count.
    func npcHasClearWalk(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool
}

extension CellStreamerActorsPort {
    @discardableResult public func moveActor(
        _ actor: ReferenceKey, to point: SIMD3<Float>, staticVia: [SIMD3<Float>]? = nil,
        gait: LocomotionGait? = nil, runSlowdown: FollowSettings? = nil,
        walkRunBlend: Float? = nil
    ) -> NPCMoveCommandResult {
        var request = ActorMoveRequest(actor, to: point)
        request.staticVia = staticVia
        request.gait = gait
        request.runSlowdown = runSlowdown
        request.walkRunBlend = walkRunBlend
        return moveActor(request)
    }
}

extension CellStreamerActorsPort {
    @discardableResult public func faceActor(
        _ actor: ReferenceKey, towards point: SIMD3<Float>
    ) -> Bool {
        faceActor(actor, towards: point, toleranceDegrees: nil)
    }
}
