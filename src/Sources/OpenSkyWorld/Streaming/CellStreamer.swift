// The main-thread face of cell streaming. Each frame it diffs the grid around
// the camera, sends missing cells to the off-main runner, integrates finished
// builds under a budget, and hands the scene to a sink
// (docs/skyrim/world/cell-streaming.md).

import Foundation
import OpenSkyAudio
public import OpenSkyCells
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyNavigation
public import OpenSkyPhysics
public import OpenSkyPlayer
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyTerrain
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

public typealias SettledBodyHandler = (
    ReferenceKey, ReferenceTransformOverride, CellSceneLocation
) -> Void

public final class CellStreamer {
    public let doorState = CellStreamerDoorState()
    public let events = CellStreamerEvents()
    /// Receives the recomposed scene whenever it changes (integration or
    /// unload). `camera` is non-nil only on the first integrated cell -- the
    /// framing reseed that snaps the view onto the launch cell once it
    /// arrives; later changes pass nil so they never yank the free-fly view.
    public typealias SceneSink = (RenderScene, SceneCamera?) -> Void

    public static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky", category: "CellStream"
    )

    public var grid: CellGridManager
    /// The worldspace the exterior cells come from. A door or a teleport changes it.
    public private(set) var worldspaceEditorID: String
    public var composition = CellSceneComposition() {
        didSet { sceneRevision &+= 1 }
    }

    /// Rises on every change that can move an actor or change which actors are
    /// resident: the composition, the interior scene, and the poses of the NPC movement.
    public var actorPoseRevision: UInt64 {
        sceneRevision &+ npcMovementState.poseRevision
    }

    private var sceneRevision: UInt64 = 0
    public var core = CellStreamCore()
    public let runner: any CellBuildRunning

    /// The asset cache sizes, when the runner keeps a cache.
    public var cachedAssetCounts: CachedAssetCounts? {
        ExteriorSwitch(owner: self).cachedAssetCounts
    }

    public let sink: SceneSink
    /// Retained for deterministic walk benchmarks that inspect nearby doors.
    /// Production use-key activation is view-ray based.
    public static let doorActivationRadius = InteractionRay.defaultMaximumDistance

    /// The world state each build runs against, read on the main thread at dispatch. The
    /// default is the plugin baseline.
    public var stateSource: () -> WorldStateSnapshot = { .empty }
    /// Plugin records for references no resident cell holds.
    public var placedRecords: PlacedRecordLookup? {
        didSet { pluginPlacements = [:] }
    }

    /// Plugin placements already read. A read decodes the reference's cell and
    /// worldspace records, and the off-screen schedules ask for the same ones each step.
    var pluginPlacements: [ReferenceKey: PluginPlacement?] = [:]

    /// Desired requests not yet submitted. Only one build reaches the runner
    /// at a time, so recentering can discard obsolete backlog before it does
    /// I/O and eviction always queues ahead of the next build. Readable (not
    /// writable) cross-file for the inspection satellite.
    public internal(set) var requests: [CellCoordinate] = []
    /// Resident cells awaiting a world-state rebuild, oldest request first.
    /// Kept apart from `requests` so first loads keep their center-out order.
    /// Details in the CellStreamerRuntimeState satellite.
    public var rebuildRequests: [CellCoordinate] = []
    /// Cells whose rebuild goes before the first loads, such as the cell of a cart a
    /// script just tethered; kept until the rebuild is dispatched.
    public var urgentRebuilds: Set<CellCoordinate> = []
    /// The last build was a rebuild near the center, so a waiting first load goes next.
    var nearRebuildWentLast = false
    /// The last rebuild near the center was the center cell, so a neighbour goes next.
    var centerRebuildWentLast = false
    /// Highest journal sequence of a mutation attributed to each cell. A
    /// resident scene is current exactly while its `stateSequence` is at
    /// least this value.
    public var cellMutationSequence: [CellCoordinate: UInt64] = [:]
    /// Same, for the interior scene currently owning the view.
    public var interiorMutationSequence: UInt64 = 0
    /// True while the in-flight door transition is an interior rebuild rather
    /// than a player-driven move, which suppresses the camera teleport.
    public var interiorRebuildInFlight = false
    var activeBuild: CellCoordinate?
    /// Requested cells whose files a warm-up already asked for; a cell leaves on dispatch.
    var warmedCells: Set<CellCoordinate> = []

    /// Finished builds drained from the runner, awaiting integration. Bounded
    /// by the grid size: at most one entry per in-flight cell. Readable (not
    /// writable) cross-file for the inspection satellite.
    public internal(set) var pending: [CellBuildResult] = []
    /// Set once the first drawable cell frames the camera, or a move places it;
    /// every later recompose passes a nil camera so the free-fly view is left alone.
    var hasSeededCamera = false
    /// The camera position of the last update; far NPC work runs less often.
    var viewerPosition: SIMD3<Float>?
    /// The fly camera is in use. The game then tests the distant LOD from any height.
    public var isFreeFly = false
    var outdoors = OutdoorWorldspace()
    /// The way the camera looked at the last update, from its interaction ray.
    private(set) var viewerForward: SIMD3<Float>?
    /// While held, nothing loads: the main menu shows before the player picks a start.
    public var isHeld = false
    /// Times the streamer's own stages, such as the crosshair pick and physics.
    public var profiler: FrameProfiler?
    /// The center of the newest distant ring request. The coverage satellite
    /// shares this state, so it is not private.
    public var requestedLODCenter: CellCoordinate?
    /// The cells the ring being built leaves out. One ring builds at a time.
    var lodRequestHiddenCells: Set<CellCoordinate>?
    /// The cells the ring on screen leaves out; nil while no ring is on screen.
    public internal(set) var liveLODHiddenCells: Set<CellCoordinate>?
    /// The center of the ring on screen.
    var liveLODCenter: CellCoordinate?
    /// A reference the ring draws changed, so the ring is built again.
    var lodRebuildWanted = false
    /// The visibility data of the last ring asked for; nil when it drew every block.
    var lodVisibilityAsked: LODVisibilityInput?
    /// Rings swapped in since the session started, for `state frame`.
    var ringSwapCount = 0
    /// Cells a ring swap put on screen whose scripts have not attached yet.
    var queuedAttachments = AttachmentQueue()
    /// The center whose distant ring was last integrated or failed.
    public internal(set) var settledLODCenter: CellCoordinate?
    /// The center whose quick first ring was rebuilt once to add its large references.
    var largeReferenceRequestCenter: CellCoordinate?
    /// The world map's LOD, which replaces the loaded world while the map draws.
    public internal(set) var mapLOD = WorldMapLOD()
    /// Built cells the ring on screen still draws LOD over. Each waits off screen
    /// for a ring that leaves its place out, then both swap in together.
    public var stagedCells: [CellCoordinate: CellScene] = [:]
    /// The cell whose sky mode holds: the interior, else the center cell.
    public var skyScene: CellScene? {
        interiorScene ?? composition.cells[grid.center]
    }

    public var interiorScene: CellScene? {
        didSet {
            sceneRevision &+= 1
            interiorRevision &+= 1
            interiorActorPlacements = InteriorPlacements(scene: interiorScene)
        }
    }

    /// The boxes the local map shows, measured by `measureAreaBounds`.
    public internal(set) var areaBounds = LoadedAreaBounds()
    /// The near grid was whole once since the exterior was last reset.
    var gridWasResolved = false
    private(set) var interiorRevision: UInt64 = 0
    /// Each resident parent's activate children, and the resident revisions it was built at.
    var activateChildIndex: (revision: SIMD2<UInt64>, children: [FormID: [ActivateChild]])?

    /// Nil outside an interior, where `composition` answers instead.
    private(set) var interiorActorPlacements = InteriorPlacements(scene: nil)
    public var transitionInFlight: FormID?
    public var interactionTarget: InteractionTarget?
    /// The nearest collision the view ray met in the last pick, usable or not.
    public var interactionRayHit: InteractionRayHit?
    /// Everything Talk activation needs from the streamer.
    public var talk = TalkTargetingSeam()
    /// How far a reference is drawn from where its cell was built; nil for one at rest.
    public var drawnMove: ((FormID) -> float4x4?)?
    /// The lock check in front of every use-key activation.
    public var activationGate = ActivationGateSeam()
    /// Each sequence door's leaf moves from rest, by reference; its collision follows.
    public var sequenceDoorLeaves: [UInt32: [float4x4]] = [:]
    /// The doors that are open or moving; the navigation graph flags the triangles under them.
    public var navigationDoorObstacles: [NavigationDoorObstacle] = [] {
        didSet {
            guard navigationDoorObstacles != oldValue else { return }
            navigation.setDoorObstacles(navigationDoorObstacles)
        }
    }

    /// Every navmesh of the load order; a path plans its route over them first.
    public var navmeshRoutes: NavmeshRouteMap? {
        get { navigation.routes }
        set { navigation.routes = newValue }
    }

    /// Simulated rigid bodies, reconciled against residency each frame.
    public var dynamicBodies = DynamicBodyWorld()
    /// True while a settled body's transform is written. The body already draws
    /// at that pose, so the write rebuilds no cell; a later build bakes it in.
    public var isRecordingSettledBody = false
    /// Resident graph, repath backlog and completion sink.
    public var navigationState = CellStreamerNavigationState()
    /// Active NPC capsules, their drive, and app callbacks.
    public var npcMovementState = CellStreamerNPCMovementState()

    /// - Parameters:
    ///   - center: grid center at launch (streaming starts on FirstRenderCell).
    ///   - worldspace: the worldspace the runner's provider starts in.
    ///   - radius: rings around center (default 2 -> 5x5).
    ///   - runner: off-main build executor (a serial queue, or a test fake).
    ///   - sink: recomposed-scene handoff (Renderer.setScene in the app).
    public init(
        center: CellCoordinate,
        worldspace: String = FirstRenderCell.worldspaceEditorID,
        radius: Int32 = CellGridManager.defaultRadius,
        runner: any CellBuildRunning,
        sink: @escaping SceneSink
    ) {
        worldspaceEditorID = worldspace
        grid = CellGridManager(
            initialPosition: CellGridManager.cellCenter(of: center),
            radius: radius
        )
        self.runner = runner
        self.sink = sink
        triggers.registerTriggerLog()
    }

    /// One frame: collects finished builds, re-grids around the camera,
    /// integrates at most one drawable build, and sinks the scene on a change.
    /// Trigger occupancy is tested here once per frame, never in the 120 Hz
    /// substep loop. `playerCapsule` is nil when the player is not walking.
    /// `transitionTime` is the frame's unpaused wall time, which a door's hold counts in;
    /// nil uses `frameTime`.
    public func update(
        cameraPosition: SIMD3<Float>,
        interactionRay: InteractionRay? = nil,
        activate: Bool = false,
        playerCapsule: PlayerCapsuleState? = nil,
        frameTime: Float = 0,
        transitionTime: Float? = nil
    ) {
        FrameUpdate(owner: self).update(
            cameraPosition: cameraPosition,
            interactionRay: interactionRay,
            activate: activate,
            playerCapsule: playerCapsule,
            frameTime: frameTime,
            transitionTime: transitionTime
        )
    }

    /// Trigger volumes and automatic doors the player stands in, then the world systems.
    private func updatePlayerSpaces(_ capsule: PlayerCapsuleState?, frameTime: Float) {
        profiler.measure("triggers") {
            triggers.updateTriggerOccupancy(capsule)
            transitions.updateAutomaticDoors(feet: capsule?.feetPosition ?? doorState.riderFeet)
            ambience.updatePlacedAcousticSpace(capsule)
        }
        navigation.advanceWorldSystems(frameTime: frameTime, player: capsule)
    }

    // MARK: - Integration
}

extension CellStreamer {}

// MARK: - Worldspace changes

extension CellStreamer {
    /// Moves the exterior to another worldspace at `camera`, for a teleport. The
    /// runner switches after the builds it already holds, whose results are dropped.
    public func enterWorldspace(_ editorID: String, camera: SceneCamera) {
        if let previous = interiorScene {
            transitions.abandonInteriorRebuild()
            interiorScene = nil
            doorState.interiorSourceDoor = nil
            interiorMutationSequence = 0
            triggers.emitCellDetached(previous)
            coverage.evictUnused(previous.assets)
        }
        residents.updateInteractionTarget(ray: nil)
        runner.enqueueWorldspaceChange(editorID)
        switchExterior(to: editorID, at: camera.walkFeetPosition ?? camera.eye)
        hasSeededCamera = true
        sink(props.viewScene(), camera)
        ambience.invalidateAmbienceContext()
        ambience.invalidateMusicContext()
    }

    /// Drops every exterior cell, staged cell, and the distant ring, then
    /// recenters the grid at `position` in `editorID`. The runner must already
    /// build in `editorID`, or have that change queued.
    func switchExterior(to editorID: String, at position: SIMD3<Float>) {
        ExteriorSwitch(owner: self).switchExterior(to: editorID, at: position)
    }

    /// Starts the exterior at `position` while no cell has framed the view yet,
    /// so a start picked in the main menu loads there and not at the launch cell.
    public func moveStart(to position: SIMD3<Float>) {
        guard !hasSeededCamera, activeBuild == nil, requestedLODCenter == nil else { return }
        builds.resetExterior(at: position)
        hasSeededCamera = true
    }
}

extension CellStreamer {
    public func noteDoorTransitionFailure() {
        doorState.doorTransitionFailureCount += 1
    }
}

extension CellStreamer {
    public var actors: ActorSteps {
        ActorSteps(streamer: self)
    }

    public var residents: ResidentSteps {
        ResidentSteps(streamer: self)
    }

    public var collision: CollisionSteps {
        CollisionSteps(streamer: self)
    }

    public var physics: PhysicsSteps {
        PhysicsSteps(streamer: self)
    }

    public var transitions: TransitionSteps {
        TransitionSteps(streamer: self)
    }

    public var runtimeStates: RuntimeStateSteps {
        RuntimeStateSteps(streamer: self)
    }

    public var props: PropSteps {
        PropSteps(streamer: self)
    }

    public var coverage: CoverageSteps {
        CoverageSteps(streamer: self)
    }

    public var triggers: TriggerSteps {
        TriggerSteps(streamer: self)
    }

    public var navigation: NavigationSteps {
        NavigationSteps(streamer: self)
    }

    public var builds: BuildSteps {
        BuildSteps(streamer: self)
    }

    public var ambience: AmbienceSteps {
        AmbienceSteps(streamer: self)
    }

    /// The NPC movers: walking, facing, resting, riding, and their saved state.
    public struct ActorSteps {
        let streamer: CellStreamer
    }

    /// The resident references, the interaction target, and activation.
    public struct ResidentSteps {
        let streamer: CellStreamer
    }

    /// One activation, apart from the resident reads.
    struct Activation {
        let streamer: CellStreamer
        /// The player pressed the use key, so a refusal is reported as a failed press.
        var isPress = false
        /// The actor `target` names. Nil for an object, which can be a talking activator.
        var speaker: ReferenceKey?
    }

    /// Ground, water, and collision queries against the resident cells.
    public struct CollisionSteps {
        let streamer: CellStreamer
    }

    /// The dynamic bodies, water, and the moving collision of a frame.
    public struct PhysicsSteps {
        let streamer: CellStreamer
    }

    /// Door transitions, worldspace changes, and automatic doors.
    public struct TransitionSteps {
        let streamer: CellStreamer
    }

    /// The saved world state of resident references, enable parents, and hazards.
    public struct RuntimeStateSteps {
        let streamer: CellStreamer
    }

    /// Actor props and animated objects.
    public struct PropSteps {
        let streamer: CellStreamer
    }

    /// Which cells must load, in which order, and the counts that show it.
    public struct CoverageSteps {
        let streamer: CellStreamer
    }

    /// Trigger volumes and the Papyrus events of resident cells.
    public struct TriggerSteps {
        let streamer: CellStreamer
    }

    /// Path finding over the resident navigation meshes, and its overlay.
    public struct NavigationSteps {
        let streamer: CellStreamer
    }

    /// The music and ambient sound of the cells around the player.
    /// The build pipeline: dispatch, integrate, and recompose the resident cells.
    public struct BuildSteps {
        let streamer: CellStreamer
    }

    public struct AmbienceSteps {
        let streamer: CellStreamer
    }
}

/// The NPC movement engine, a part of the actor part.
struct CellNPCMovers {
    let streamer: CellStreamer
}

extension CellStreamer {
    /// Reads cached asset counts and switches the exterior.
    struct ExteriorSwitch {
        let owner: CellStreamer

        var cachedAssetCounts: CachedAssetCounts? {
            let runner = owner.runner
            return (runner as? SerialCellBuildRunner)?.cachedAssetCounts
        }

        func switchExterior(to editorID: String, at position: SIMD3<Float>) {
            let events = owner.events
            owner.builds.resetExterior(at: position)
            owner.worldspaceEditorID = editorID
            events.onWorldspaceChanged(editorID)
        }
    }
}

extension CellStreamer {
    /// Runs the streamer's update for one frame.
    struct FrameUpdate {
        let owner: CellStreamer
    }
}

extension CellStreamer.FrameUpdate {
    /// One frame: collects finished builds, re-grids around the camera,
    /// integrates at most one drawable build, and sinks the scene on a change.
    /// Trigger occupancy is tested here once per frame, never in the 120 Hz
    /// substep loop. `playerCapsule` is nil when the player is not walking.
    /// `transitionTime` is the frame's unpaused wall time, which a door's hold counts in;
    /// nil uses `frameTime`.
    func update(
        cameraPosition: SIMD3<Float>,
        interactionRay: InteractionRay? = nil,
        activate: Bool = false,
        playerCapsule: PlayerCapsuleState? = nil,
        frameTime: Float = 0,
        transitionTime: Float? = nil
    ) {
        guard !owner.isHeld else { return }
        let profiler = owner.profiler
        owner.measureAreaBounds()
        owner.viewerPosition = cameraPosition
        if let interactionRay {
            owner.viewerForward = interactionRay.direction
        }
        let completedLOD = profiler.measure("collectBuilds") {
            let completed = owner.runner.drainCompleted()
            if !completed.isEmpty {
                owner.pending.append(contentsOf: completed.filter(owner.builds.builtHere))
                owner.activeBuild = nil
            }
            return owner.runner.drainCompletedDistantLOD().filter(owner.builds.builtHere)
        }
        if owner.mapLODSteps.integrate() {
            owner.builds.recomposeAndSink()
        }
        let transition = owner.transitions
            .drainDoorTransitions(frameTime: transitionTime ?? frameTime)
        let doorFinished = profiler.measure("doorTransition") {
            owner.transitions.finishDoorTransition(transition)
        }
        if doorFinished {
            owner.coverage.discardDistantLOD(completedLOD)
            return
        }
        let isInside = profiler.measure("interior") {
            owner.transitions.updateInteriorIfNeeded(completedLOD: completedLOD)
        }
        if isInside {
            pick(interactionRay, activate: activate)
            // Interiors carry most authored trigger volumes, so the test runs
            // on this path too rather than only on the exterior tail below.
            owner.updatePlayerSpaces(playerCapsule, frameTime: frameTime)
            return
        }

        profiler.measure("integrate") {
            var sceneChanged = owner.props.integrateActorProps()
            if streamGrid(cameraPosition: cameraPosition) {
                sceneChanged = true
            }
            if owner.builds.integrateOneBuild() {
                sceneChanged = true
            }
            if owner.coverage.integrateDistantLOD(completedLOD) {
                sceneChanged = true
            }
            owner.triggers.emitNextQueuedAttachment()
            if sceneChanged {
                owner.builds.recomposeAndSink()
            }
        }
        pick(interactionRay, activate: activate)
        profiler.measure("dispatchBuilds") {
            owner.builds.dispatchNextBuild()
            owner.coverage.requestDistantLODIfNeeded()
            owner.builds.emitCenterRegionsIfChanged()
            owner.ambience.emitAmbienceContextIfNeeded()
            owner.ambience.emitMusicContextIfNeeded()
        }
        owner.updatePlayerSpaces(playerCapsule, frameTime: frameTime)
    }

    /// The crosshair pick, then its activation.
    private func pick(_ ray: InteractionRay?, activate: Bool) {
        owner.profiler.measure("crosshairPick") {
            owner.residents.updateInteractionTarget(ray: ray)
            if activate {
                owner.residents.activateInteractionTarget()
            }
        }
    }

    /// Moves the loaded grid to the camera. True when a cell left the scene.
    func streamGrid(cameraPosition: SIMD3<Float>) -> Bool {
        var changed = false
        // Renderer starts on its demo pose. Keep the configured launch grid
        // fixed until the first drawable cell supplies the framing camera.
        // A fixed-dimensions world keeps its grid on the `WCTR` cell as the player walks.
        let fixedCentre = owner.composition.cells.values.lazy.compactMap(\.fixedAreaCentre).first
        let effectivePosition = if let fixedCentre {
            CellGridManager.cellCenter(
                of: CellCoordinate(x: Int32(fixedCentre.x), y: Int32(fixedCentre.y))
            )
        } else if owner.hasSeededCamera {
            cameraPosition
        } else {
            CellGridManager.cellCenter(of: owner.grid.center)
        }
        if let diff = owner.grid.update(
            cameraPosition: effectivePosition,
            loaded: owner.core.accountedCells
        ) {
            let actions = owner.core.apply(diff: diff)
            owner.requests.removeAll { !owner.core.inFlight.contains($0) }
            owner.warmedCells.formIntersection(owner.requests)
            owner.runtimeStates.pruneRebuildState()
            owner.coverage.discardStagedCells(outside: owner.grid.desiredCells)
            // A cell a ring leaves out stays until a ring covers its place.
            let removals = actions.removals.filter { !owner.coverage.isHiddenByAnyRing($0) }
            if !removals.isEmpty {
                owner.coverage.unload(removals)
                changed = true
            }
            owner.requests.append(contentsOf: owner.coverage.requestsNearestFirst(actions.requests))
        }
        // The player is outdoors in this worldspace once the cell under it is loaded.
        if owner.composition.cells[owner.grid.center] != nil {
            owner.outdoors.note(owner.worldspaceEditorID)
        }
        return changed
    }
}
