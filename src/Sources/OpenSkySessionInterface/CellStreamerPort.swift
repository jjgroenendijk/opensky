import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What the world adapters use of `CellStreamer`.
public protocol CellStreamerPort: CellStreamerReadoutsPort, PapyrusWorldReferenceSource {
    associatedtype Actors: CellStreamerActorsPort
    var actors: Actors { get }
    associatedtype Residents: CellStreamerResidentsPort
    var residents: Residents { get }
    associatedtype Collision: CellStreamerCollisionPort
    var collision: Collision { get }
    associatedtype Events: CellStreamerEventsPort
    var events: Events { get }
    associatedtype ActivationGateSeam: ActivationGateSeamPort
    associatedtype CellScene: CellScenePort
    associatedtype CellSceneComposition: CellSceneCompositionPort
    associatedtype TalkTargetingSeam: TalkTargetingSeamPort
    var activationGate: ActivationGateSeam { get set }
    var actorPoseRevision: UInt64 { get }
    /// The boxes the local map shows.
    var areaBounds: LoadedAreaBounds { get }
    var composition: CellSceneComposition { get set }
    var currentCellLocation: CellSceneLocation? { get }
    var dynamicBodies: DynamicBodyWorld { get set }
    /// A loading screen covers the move, so the loose bodies settle before it ends.
    func beginBodyArrival()
    /// Puts the parts of each moved object with several bodies in the world state, for a save.
    func storeObjectBodies()
    func enterWorldspace(_ editorID: String, camera: SceneCamera)
    /// Draws the world map's LOD of `worldspace` in place of the loaded world; nil ends it.
    func showWorldMapLOD(_ worldspace: String?)
    /// The world whose map LOD draws.
    var worldMapLODWorld: String? { get }
    /// The land height of the map LOD under a point; nil without a block there.
    func worldMapLandHeight(at point: SIMD2<Float>) -> Float?
    /// The map LOD's block count once built.
    var worldMapLODBlockCount: Int? { get }
    var interactionTarget: InteractionTarget? { get }
    var interactionRayHit: InteractionRayHit? { get }
    var interiorMutationSequence: UInt64 { get }
    var interiorRebuildInFlight: Bool { get set }
    var interiorScene: CellScene? { get }
    var isHeld: Bool { get set }
    var isInterior: Bool { get }
    /// Where the last finished door put the player.
    var lastDoorArrival: SIMD3<Float>? { get }
    func leaveInterior(camera: SceneCamera)
    var placedRecords: PlacedRecordLookup? { get }
    var navmeshRoutes: NavmeshRouteMap? { get }
    /// The candidate whose triangles hold `point` or lie nearest it; nil when none is loaded.
    func loadedNavmesh(among candidates: [FormID], at point: SIMD3<Float>) -> FormID?
    var playerRegions: [FormID] { get }
    /// The `FULL` names of the player's cell and its worldspace.
    var playerCellNames: (cell: LString?, world: LString?) { get }
    /// Poses the collision of the graph objects by their bones, and of the references hung
    /// from them by their own world moves.
    func poseMovingCollision(
        bones: (UInt32) -> [simd_float4x4]?, childMove: (UInt32) -> simd_float4x4?
    )
    var residentCellLocations: Set<CellSceneLocation> { get }
    var sequenceDoorLeaves: [UInt32: [float4x4]] { get set }
    var navigationDoorObstacles: [NavigationDoorObstacle] { get set }
    /// The bodies of each resident door that cuts the navmesh while it is not closed.
    var navigationDoorPieces: [FormID: [NavigationObstaclePiece]] { get }
    func navigationObstacleCuts(near point: SIMD3<Float>, radius: Float) -> [NavigationObstacleCut]
    func setActorProps(_ props: [ActorPropAttachment], on actor: FormID)
    var startAreaReady: Bool { get }
    var talk: TalkTargetingSeam { get set }
    var transitionInFlight: FormID? { get }
    var worldspaceEditorID: String { get }

    func moveStart(to position: SIMD3<Float>)
    /// Forgets the worldspace the player was last outdoors in. `indoors` tells whether the
    /// load puts the player into an interior.
    func gameLoaded(indoors: Bool)
    @discardableResult func requestDoorTransition(from sourceDoor: FormID) -> Bool
    /// The `Open` sequence of a used load door ended.
    func loadDoorOpened(_ door: FormID)
    /// A used load door left before its `Open` sequence ended.
    func loadDoorLeft(_ door: FormID)
    func requestRebuild(of location: CellSceneLocation)
    /// Whether the loaded scene of `location` is older than the newest change to its cell.
    func awaitsRebuild(of location: CellSceneLocation) -> Bool
    /// A rebuild that goes before the first loads still queued.
    func requestUrgentRebuild(of location: CellSceneLocation)
}

/// One move order, so the port requirement stays under the parameter cap.
public struct ActorMoveRequest {
    public var actor: ReferenceKey
    public var point: SIMD3<Float>
    /// The points before `point` of a static-pathing walk; nil walks the navmesh.
    public var staticVia: [SIMD3<Float>]?
    public var gait: LocomotionGait?
    public var runSlowdown: FollowSettings?
    public var walkRunBlend: Float?
    /// The interior or worldspace of `point`, when it may be another than the actor's.
    public var targetSpace: NavigationTargetSpace?
    /// A fighter's move, which may take the slot of a walker that is not fighting.
    public var isCombat = false
    /// A fighter that slows down at its target loses speed at the harder rate.
    public var brakesHard = false
    /// A fighter's path that ends further than this from `point` is refused.
    public var endTolerance: Float?
    /// How near to `point` counts as there; nil uses the actor's default.
    public var goalRadius: PackageGoalRadius?
    /// The walk ends with a facing, so its path is searched without a straight line first.
    public var asksFacing = false
    public var limits = WalkLimits()

    public init(_ actor: ReferenceKey, to point: SIMD3<Float>) {
        self.actor = actor
        self.point = point
    }
}
