// Streamed navigation reconciliation and query surface. Like
// CellStreamerPhysics, this derives lifetime from resident scenes each frame:
// coverage swaps, door transitions and state rebuilds therefore need no
// navigation-specific callbacks.

import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyWorldInterface
import simd

public struct CellStreamerNavigationState {
    public var graph = RuntimeNavigationGraph()
    public var repathRequests: [NavigationRepathRequest] = []
    public var onRepath: ((NavigationRepathResponse) -> Void)?
    /// Most recently completed path, retained only as the debug-overlay source.
    public var lastPath: NavigationPath?
    /// Seconds since the moving obstacle pieces were last cut.
    public var secondsSinceMovingCut: Float = .infinity
    /// Seconds since the last batch of cuts.
    var secondsSinceBatch: Float = .infinity
    /// The open doors that wait for the next batch.
    var waitingDoors: [NavigationDoorObstacle]?
}

extension CellStreamer.NavigationSteps {
    /// Named frame budget: a crowd may invalidate together after an unload,
    /// but only this many queued paths can consume A* work in one frame.
    public static let maximumNavigationRepathsPerFrame = 2

    /// Immediate query for user-driven and inspection callers. Actor followers
    /// use the queued repath surface below so a crowd cannot spike one frame.
    public func findPath(_ query: NavigationPathQuery) -> NavigationPathResult {
        reconcileNavigation()
        let result = streamer.navigationState.graph.findPath(query)
        rememberNavigationPath(from: result)
        return result
    }

    /// Every navmesh of the load order; a path plans its route over them first.
    var routes: NavmeshRouteMap? {
        get { streamer.navigationState.graph.routes }
        nonmutating set { streamer.navigationState.graph.routes = newValue }
    }

    /// Flags the triangles under open or moving doors: at once after a quiet time, else in
    /// the next batch.
    func setDoorObstacles(_ obstacles: [NavigationDoorObstacle]) {
        streamer.navigationState.waitingDoors = obstacles
        guard isBatchDue, let doors = takeWaitingDoors() else { return }
        streamer.navigationState.graph.setDoorObstacles(doors)
        streamer.navigationState.secondsSinceBatch = 0
    }

    private var isBatchDue: Bool {
        streamer.navigationState.secondsSinceBatch >= NavigationObstaclePiece.batchSeconds
    }

    private func takeWaitingDoors() -> [NavigationDoorObstacle]? {
        defer { streamer.navigationState.waitingDoors = nil }
        return streamer.navigationState.waitingDoors
    }

    func obstacleCuts(near point: SIMD3<Float>, radius: Float) -> [NavigationObstacleCut] {
        streamer.navigationState.graph.obstacleCuts(near: point, radius: radius)
    }

    func openEdges(
        near point: SIMD3<Float>, within radius: Float
    ) -> [(start: SIMD2<Float>, end: SIMD2<Float>)] {
        streamer.navigationState.graph.openEdges(near: point, within: radius)
    }

    func groundNormal(under point: SIMD3<Float>) -> SIMD3<Float>? {
        streamer.navigationState.graph.groundNormal(under: point)
    }

    func spots(near point: SIMD3<Float>, within radius: Float, largeActor: Bool) -> [SIMD3<Float>] {
        streamer.navigationState.graph.spots(near: point, within: radius, largeActor: largeActor)
    }

    public func navigationPathIsCurrent(
        _ path: NavigationPath,
        target: SIMD3<Float>,
        targetMoveTolerance: Float = NavigationPathQuery.defaultTargetMoveTolerance
    ) -> Bool {
        reconcileNavigation()
        return streamer.navigationState.graph.pathIsCurrent(
            path, target: target, targetMoveTolerance: targetMoveTolerance
        )
    }

    public func requestNavigationRepath(_ request: NavigationRepathRequest) {
        streamer.navigationState.repathRequests.removeAll { $0.identifier == request.identifier }
        streamer.navigationState.repathRequests.append(request)
    }

    func advanceWorldSystems(frameTime: Float, player: PlayerCapsuleState?) {
        let profiler = streamer.profiler
        profiler.measure("physics") {
            streamer.physics.advancePhysics(frameTime: frameTime, player: player)
        }
        profiler.measure("npcMovement") { streamer.actors.advanceNPCMovement(frameTime: frameTime) }
        streamer.navigationState.secondsSinceMovingCut += max(frameTime, 0)
        streamer.navigationState.secondsSinceBatch += max(frameTime, 0)
        profiler.measure("navigation") { advanceNavigation() }
    }

    public func advanceNavigation() {
        reconcileNavigation()
        let count = min(
            Self.maximumNavigationRepathsPerFrame,
            streamer.navigationState.repathRequests.count
        )
        guard count > 0 else { return }
        let requests = Array(streamer.navigationState.repathRequests.prefix(count))
        streamer.navigationState.repathRequests.removeFirst(count)
        for request in requests {
            let result = streamer.navigationState.graph.findPath(request.query)
            rememberNavigationPath(from: result)
            streamer.navigationState.onRepath?(NavigationRepathResponse(
                identifier: request.identifier,
                result: result
            ))
        }
    }

    /// Adds every newly resident/rebuilt cell and drops every departed one.
    public func reconcileNavigation() {
        let resident = residentNavigationScenes()
        defer { reconcileMovingObstacles(in: Array(resident.values)) }
        streamer.navigationState.graph.cuttingObstaclesOnce { graph in
            graph.retainCells(Set(resident.keys))
            for location in resident.keys.sorted(by: CellSceneLocation.isOrderedBefore) {
                guard
                    let scene = resident[location],
                    graph.installedCells[location] != scene.stateSequence
                else {
                    continue
                }
                graph.setCell(location, scene: scene)
            }
        }
    }

    /// Cuts the navmesh again under an animated obstacle or an awake loose body once one of
    /// its parts moved more than 5 units or turned more than 5 degrees, and 1 s has passed
    /// since the last cut. A piece that comes, goes, or falls asleep, and a door that opens
    /// or closes, cut in the next batch. Batches come at most every 0.5 s
    /// (docs/skyrim/formats/navmesh.md#obstacle-references).
    private func reconcileMovingObstacles(in scenes: [CellScene]) {
        guard isBatchDue else { return }
        let doors = takeWaitingDoors()
        let state = streamer.navigationState
        let loose = streamer.dynamicBodies.bodies.filter { !$0.definition.navigationPieces.isEmpty }
        let posed = scenes.flatMap(\.doorCollision).flatMap { collision in
            collision.obstaclePieces(
                leafDeltas: streamer.sequenceDoorLeaves[collision.reference.rawValue]
            )
        } + loose.filter { !$0.isSleeping }.flatMap(\.posedNavigationPieces)
        let settled = loose.filter(\.isSleeping).flatMap(\.posedNavigationPieces)
        let cut = state.graph.movingObstacles
        let joined = posed.count != cut.count
            || zip(posed, cut).contains { $0.reference != $1.reference }
            || settled != state.graph.settledObstacles
        let moved = state.secondsSinceMovingCut >= NavigationObstaclePiece.recutSeconds
            && zip(posed, cut).contains { $0.needsRecut(since: $1) }
        guard joined || moved || doors != nil else { return }
        streamer.navigationState.secondsSinceBatch = 0
        streamer.navigationState.graph.cuttingObstaclesOnce { graph in
            if let doors {
                graph.setDoorObstacles(doors)
            }
            if joined || moved {
                graph.setMovingObstacles(posed, settled: settled)
            }
        }
        if joined || moved {
            streamer.navigationState.secondsSinceMovingCut = 0
        }
    }

    private func residentNavigationScenes() -> [CellSceneLocation: CellScene] {
        var resident: [CellSceneLocation: CellScene] = [:]
        if let interiorScene = streamer.interiorScene, let location = interiorScene.location {
            resident[location] = interiorScene
        } else {
            for scene in streamer.composition.cells.values {
                guard let location = scene.location else { continue }
                resident[location] = scene
            }
        }
        return resident
    }

    private func rememberNavigationPath(from result: NavigationPathResult) {
        switch result {
        case let .path(path):
            streamer.navigationState.lastPath = path
        case .miss:
            streamer.navigationState.lastPath = nil
        }
    }
}

extension CellStreamer {
    public func navigationObstacleCuts(
        near point: SIMD3<Float>, radius: Float
    ) -> [NavigationObstacleCut] {
        navigation.obstacleCuts(near: point, radius: radius)
    }
}
