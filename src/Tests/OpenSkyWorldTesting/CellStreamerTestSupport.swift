// Shared streaming test doubles. `ManualCellBuildRunner` started life inside
// CellStreamerTests.swift and is used by every streaming suite, so it lives
// here at file scope, away from that file's size cap.

import Foundation
@testable public import OpenSkyCells
@testable public import OpenSkyFormatsCore
@testable public import OpenSkyFormatsESM
@testable import OpenSkyRendering
@testable public import OpenSkyTerrain
@testable public import OpenSkyWorldState

/// Test build runner: the test stages completions and controls their order,
/// standing in for the serial DispatchQueue without any async timing.
nonisolated public final class ManualCellBuildRunner: CellBuildRunning {
    public private(set) var enqueued: [CellCoordinate] = []
    public private(set) var evictedMeshKeys: [Set<String>] = []
    public private(set) var evictedTextureKeys: [Set<String>] = []
    public private(set) var enqueuedDoorTransitions: [FormID] = []
    /// World-state snapshots handed to each build, in enqueue order, so a test
    /// can check what state a build ran against.
    public private(set) var enqueuedStates: [WorldStateSnapshot] = []
    public private(set) var enqueuedDoorTransitionStates: [WorldStateSnapshot] = []
    /// Distant-LOD centers the streamer asked for, in request order.
    public private(set) var enqueuedLODCenters: [CellCoordinate] = []
    public private(set) var requestedLODVisibility: [LODVisibilityInput?] = []
    /// The cells each LOD request leaves out, newest per center.
    public private(set) var requestedLODHiddenCells: [CellCoordinate: Set<CellCoordinate>] = [:]
    public private(set) var enqueuedWorldspaces: [String] = []
    /// The cells each warm-up asked for, in request order.
    public private(set) var enqueuedWarmUps: [[CellCoordinate]] = []
    private var ready: [CellBuildResult] = []
    private var readyDoorTransitions: [DoorTransitionBuildResult] = []
    private var readyLOD: [DistantLODBuildResult] = []
    public private(set) var enqueuedActorProps: [ActorPropRequest] = []
    private var readyActorProps: [ActorPropLoadResult] = []

    public init() {}

    public func enqueue(_ coordinate: CellCoordinate, state: WorldStateSnapshot) {
        enqueued.append(coordinate)
        enqueuedStates.append(state)
    }

    public func complete(_ coordinate: CellCoordinate, with result: Result<CellScene, any Error>) {
        ready.append(CellBuildResult(coordinate: coordinate, result: result))
    }

    /// A result tagged with the worldspace the build half read.
    public func complete(
        _ coordinate: CellCoordinate,
        worldspace: String,
        with result: Result<CellScene, any Error>
    ) {
        ready.append(CellBuildResult(
            coordinate: coordinate, result: result, worldspaceEditorID: worldspace
        ))
    }

    public func enqueueWorldspaceChange(_ editorID: String) {
        enqueuedWorldspaces.append(editorID)
    }

    public func enqueueWarmUp(_ cells: [CellCoordinate]) {
        enqueuedWarmUps.append(cells)
    }

    public func enqueueActorProp(_ request: ActorPropRequest) {
        enqueuedActorProps.append(request)
    }

    /// Finishes the newest prop request with an empty model.
    public func completeActorProp() {
        guard let request = enqueuedActorProps.last else { return }
        readyActorProps.append(ActorPropLoadResult(
            request: request, result: .success(RenderModel(meshes: [], renderMaterials: [])),
            assets: CellAssets()
        ))
    }

    public func drainCompletedActorProps() -> [ActorPropLoadResult] {
        defer { readyActorProps = [] }
        return readyActorProps
    }

    public func drainCompleted() -> [CellBuildResult] {
        let out = ready
        ready.removeAll(keepingCapacity: true)
        return out
    }

    public func enqueueEviction(
        droppingMeshKeys meshKeys: Set<String>,
        droppingTextureKeys textureKeys: Set<String>
    ) {
        evictedMeshKeys.append(meshKeys)
        evictedTextureKeys.append(textureKeys)
    }

    public func enqueueDoorTransition(from sourceDoor: FormID, state: WorldStateSnapshot) {
        enqueuedDoorTransitions.append(sourceDoor)
        enqueuedDoorTransitionStates.append(state)
    }

    public func completeDoorTransition(
        from sourceDoor: FormID,
        with result: Result<DoorTransition, any Error>
    ) {
        readyDoorTransitions.append(DoorTransitionBuildResult(
            sourceDoor: sourceDoor, result: result
        ))
    }

    public func drainCompletedDoorTransitions() -> [DoorTransitionBuildResult] {
        let out = readyDoorTransitions
        readyDoorTransitions.removeAll(keepingCapacity: true)
        return out
    }

    // MARK: - Distant LOD

    /// Accepting LOD requests is what lets a test reach the coverage
    /// transition, where recenter builds stage offscreen instead of composing.
    @discardableResult
    public func enqueueDistantLOD(
        center: CellCoordinate,
        hiddenCells: Set<CellCoordinate>,
        visibility: LODVisibilityInput?,
        state _: WorldStateSnapshot
    ) -> Bool {
        enqueuedLODCenters.append(center)
        requestedLODVisibility.append(visibility)
        requestedLODHiddenCells[center] = hiddenCells
        return true
    }

    /// Finishes the ring of `center` as it was requested.
    public func completeDistantLOD(_ center: CellCoordinate, with scene: DistantLODScene) {
        readyLOD.append(DistantLODBuildResult(
            center: center, result: .success(scene),
            hiddenCells: requestedLODHiddenCells[center] ?? []
        ))
    }

    public func failDistantLOD(_ center: CellCoordinate) {
        readyLOD.append(DistantLODBuildResult(
            center: center, result: .failure(LODBuildFailure()),
            hiddenCells: requestedLODHiddenCells[center] ?? []
        ))
    }

    public func drainCompletedDistantLOD() -> [DistantLODBuildResult] {
        let out = readyLOD
        readyLOD.removeAll(keepingCapacity: true)
        return out
    }
}

/// A ring build that threw.
nonisolated struct LODBuildFailure: Error {}
