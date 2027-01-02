// Dynamic rigid bodies follow residency: each frame a new or rebuilt cell hands over its
// placements and a gone cell drops its bodies. Reconciling means coverage, door and
// rebuild changes all work without knowing physics. See docs/skyrim/physics/dynamic-bodies.md.

import OpenSkyActorPresentation
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellStreamer.PhysicsSteps {
    /// One frame of dynamic simulation: reconcile residency, shove whatever the
    /// player walked into, step the solver, then hand any newly-settled resting
    /// transform to the world state.
    func advancePhysics(frameTime: Float, player: PlayerCapsuleState?) {
        reconcileDynamicBodies()
        pushDynamicBodies(player: player, frameTime: frameTime)
        let world = stepWorld(player: player)
        if !streamer.dynamicBodies.advanceArrival(isWorldWhole: isWorldWhole, in: world) {
            streamer.dynamicBodies.advance(by: frameTime, world: world)
        }
        streamer.retainDynamicBodies(in: Set(residentDynamicBodyScenes().keys))
        for settled in streamer.dynamicBodies.drainSettledTransforms() {
            streamer.events.onBodySettled?(
                settled.key,
                ReferenceTransformOverride(placement: settled.placement),
                settled.placingCell
            )
        }
        if
            streamer.composition
                .setDynamicDrawOwnership(streamer.dynamicBodies.exteriorDrawOwnership)
        {
            // Draw ownership changes only at a cell boundary. Recompose once
            // there so the occupied cell can outlive the placing cell without
            // rebuilding either cell's baked scene.
            streamer.sink(streamer.props.viewScene(), nil)
        }
        // Published every tick rather than only when something moved: a body
        // that has settled away from where its cell drew it keeps a delta until
        // the rebuild bakes it in, so "no movement this frame" is not "no
        // displacement to draw".
        streamer.events.onDynamicPosesChanged?(streamer.dynamicBodies.instanceDeltas)
        for prop in streamer.props.residentJointedProps() {
            if let moves = streamer.dynamicBodies.partMoves(of: FormID(prop.reference)) {
                prop.pose.publish(prop.rig.pose(moves))
            }
        }
    }

    /// Every cell around the player is in, so each body has its floor.
    private var isWorldWhole: Bool {
        streamer.interiorScene != nil
            || streamer.coverage.nearGridResolved && streamer.stagedCells.isEmpty
    }

    private func stepWorld(player: PlayerCapsuleState?) -> DynamicStepWorld {
        DynamicStepWorld(
            staticCandidates: { [weak streamer] bounds in
                guard let collision = streamer?.collision else { return [] }
                return collision.staticCollisionCandidates(overlapping: bounds)
                    + collision.terrainCollisionCandidates(overlapping: bounds)
            },
            water: DynamicWaterWorld(
                sample: { [weak streamer] point in streamer?.collision.water(at: point) },
                player: player?.feetPosition
            )
        )
    }

    /// Adds the bodies of every newly resident or rebuilt cell and drops the
    /// bodies of every cell that left.
    func reconcileDynamicBodies() {
        let resident = residentDynamicBodyScenes()
        streamer.retainDynamicBodies(in: Set(resident.keys))
        for location in streamer.dynamicBodies.installedCells.keys where resident[location] == nil {
            streamer.dynamicBodies.removeCell(location)
        }
        // Cells are visited in a stable order so that two runs of the same
        // session install bodies in the same order, which the solver's
        // determinism rests on.
        for location in resident.keys.sorted(by: CellSceneLocation.isOrderedBefore) {
            guard
                let scene = resident[location],
                streamer.dynamicBodies.installedCells[location] != scene.stateSequence
            else { continue }
            streamer.placeDynamicBodies(
                scene.dynamicBodies, in: location, sequence: scene.stateSequence
            )
        }
    }

    /// Every resident cell: the interior, or the loaded exterior cells.
    var residentCellLocations: Set<CellSceneLocation> {
        // Read in place: the scenes are large, and a condition build reads this each time.
        if let interiorScene = streamer.interiorScene, let location = interiorScene.location {
            return [location]
        }
        var locations = Set<CellSceneLocation>()
        for scene in streamer.composition.cells.values {
            if let location = scene.location {
                locations.insert(location)
            }
        }
        return locations
    }

    private func residentDynamicBodyScenes() -> [CellSceneLocation: CellScene] {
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

    /// The player's shove, from how far the capsule moved since the last frame.
    /// Deriving the velocity here rather than plumbing one down keeps the
    /// capsule's own signature unchanged, and a teleport — a door transition or
    /// a reseed — is discarded rather than delivered as an enormous impulse.
    private func pushDynamicBodies(player: PlayerCapsuleState?, frameTime: Float) {
        guard let player, frameTime > 0 else {
            streamer.dynamicBodies.lastPushFeetPosition = player?.feetPosition
            return
        }
        defer { streamer.dynamicBodies.lastPushFeetPosition = player.feetPosition }
        guard let previous = streamer.dynamicBodies.lastPushFeetPosition else { return }
        let velocity = (player.feetPosition - previous) / frameTime
        guard simd_length(velocity) <= Self.maximumPushSpeed else { return }
        streamer.dynamicBodies.push(
            capsule: player.capsule,
            feetPosition: player.feetPosition,
            velocity: velocity
        )
    }

    /// Faster than this and the capsule was teleported, not walked, so the
    /// frame contributes no shove. Engine units per second; a sprint is a few
    /// hundred.
    static let maximumPushSpeed: Float = 3000
}
