// Selected-door transition dispatch + async interior/exterior scene swaps. Split
// from CellStreamer so exterior grid scheduling stays readable.

import Foundation
public import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTerrain
public import OpenSkyWorldInterface
import simd

extension CellStreamer {
    /// A door build that takes longer counts as failed, so a stuck build does not trap
    /// the player behind the cover.
    static let doorTransitionLimitSeconds: Float = 60
}

/// A door build that did not finish inside `CellStreamer.doorTransitionLimitSeconds`.
nonisolated struct DoorTransitionTimeout: Error, CustomStringConvertible {
    let sourceDoor: FormID

    var description: String {
        "the build behind door \(sourceDoor) did not finish in time"
    }
}

extension CellStreamer.TransitionSteps {
    /// The finished door builds, held until the door's fade to black has passed since the
    /// player used the door. A rebuild does not wait. A build that never arrives becomes a
    /// failure, so the cover lifts and the next transition can start.
    func drainDoorTransitions(frameTime: Float) -> [DoorTransitionBuildResult] {
        let arrived = streamer.runner.drainCompletedDoorTransitions()
        streamer.doorState.heldDoorTransitions += arrived.filter { !dropIfAbandoned($0) }
        if frameTime.isFinite, frameTime > 0 {
            streamer.doorState.doorTransitionHold = max(
                0,
                streamer.doorState.doorTransitionHold - frameTime
            )
            if streamer.transitionInFlight != nil {
                streamer.doorState.doorTransitionWait += frameTime
            }
        }
        if let timeout = abandonStuckTransition() {
            return [timeout]
        }
        startFoundRandomDoor()
        guard streamer.doorState.doorTransitionHold <= 0 || streamer.interiorRebuildInFlight
        else { return [] }
        defer { streamer.doorState.heldDoorTransitions = [] }
        return streamer.doorState.heldDoorTransitions
    }

    /// Darkens the view for a random door whose search found a target. A failed search is
    /// finished with no cover.
    private func startFoundRandomDoor() {
        guard
            let fade = streamer.doorState.randomDoorFade,
            let entry = streamer.doorState.heldDoorTransitions.last
        else { return }
        streamer.doorState.randomDoorFade = nil
        guard case .success = entry.result else { return }
        streamer.events.onDoorTransitionStarted?(fade)
        if let interaction = streamer.doorState.doorMotionInteraction {
            startDoorMotion(interaction, fade: fade)
        }
    }

    /// The door swings open and the scene swaps only once the view is black.
    func startDoorMotion(_ interaction: PlacedInteraction, fade: DoorFade) {
        streamer.doorState.doorTransitionHold = max(0, Float(fade.total))
        streamer.events.onLoadDoorUsed?(interaction.reference)
        streamer.events.onInteractionAnimation?(InteractionAnimationEvent(
            interaction: interaction,
            phase: .motionStarted
        ))
    }

    /// Gives up on a build that passed the limit. Nil while the wait goes on.
    private func abandonStuckTransition() -> DoorTransitionBuildResult? {
        guard
            let door = streamer.transitionInFlight,
            streamer.doorState.heldDoorTransitions.isEmpty,
            streamer.doorState.doorTransitionWait > CellStreamer.doorTransitionLimitSeconds
        else { return nil }
        streamer.doorState.abandonedDoors.insert(door)
        streamer.doorState.doorTransitionHold = 0
        return DoorTransitionBuildResult(
            sourceDoor: door,
            result: .failure(DoorTransitionTimeout(sourceDoor: door))
        )
    }

    /// Drops the late result of a transition that was given up. Its build moved the runner
    /// to the destination's worldspace, so the runner goes back to the one on screen.
    private func dropIfAbandoned(_ entry: DoorTransitionBuildResult) -> Bool {
        guard streamer.doorState.abandonedDoors.remove(entry.sourceDoor) != nil else {
            return false
        }
        guard case let .success(transition) = entry.result else { return true }
        streamer.coverage.evictUnused(transition.scene.assets)
        if let world = transition.worldspaceEditorID, world != streamer.worldspaceEditorID {
            streamer.runner.enqueueWorldspaceChange(streamer.worldspaceEditorID)
            // Cells queued behind the late build were built in the wrong worldspace.
            if streamer.interiorScene == nil, let position = streamer.viewerPosition {
                streamer.builds.resetExterior(at: position)
            }
        }
        return true
    }

    /// Returns true only when a successful transition replaced current view.
    public func finishDoorTransition(_ entries: [DoorTransitionBuildResult]) -> Bool {
        guard let entry = entries.last else { return false }
        streamer.transitionInFlight = nil
        streamer.doorState.randomDoorFade = nil
        streamer.doorState.automaticDoorDistances = [:]
        streamer.doorState.shownAutomaticDoor = nil
        let motionInteraction = streamer.doorState.doorMotionInteraction
        streamer.doorState.doorMotionInteraction = nil
        let isRebuild = streamer.interiorRebuildInFlight
        streamer.interiorRebuildInFlight = false
        // A cell build ahead of transition on serial queue may complete in
        // same poll. Fold it into suspended exterior state first.
        _ = streamer.builds.integrateOneBuild()
        switch entry.result {
        case let .success(transition):
            emitDoorMotion(.closed, interaction: motionInteraction)
            if !transition.newDoorLinks.isEmpty {
                streamer.events.onDoorsLinked?(transition.newDoorLinks)
            }
            if let search = transition.randomDoorSearch {
                streamer.events.onRandomDoorSearched?(search)
            }
            apply(transition: transition, sourceDoor: entry.sourceDoor, isRebuild: isRebuild)
            if !isRebuild {
                streamer.doorState.lastArrival = transition.destinationPlacement.position
                streamer.events.onDoorTransitionFinished?(transition.scene)
            }
            return true
        case let .failure(error):
            emitDoorMotion(.cancelled, interaction: motionInteraction)
            streamer.noteDoorTransitionFailure()
            if case let .randomDoorLeadsNowhere(_, search)? = error as? CellSceneError {
                if let search {
                    streamer.events.onRandomDoorSearched?(search)
                }
                streamer.events.onRandomDoorLeadsNowhere?()
            }
            if !isRebuild {
                streamer.events.onDoorTransitionFinished?(nil)
            }
            let reason = String(describing: error)
            CellStreamer.logger.warning(
                "[WARNING] door transition failed: \(reason, privacy: .public)"
            )
            return false
        }
    }

    /// Returns true while interior owns current view. Exterior composition +
    /// bookkeeping remain resident but frozen until a door returns outside.
    public func updateInteriorIfNeeded(
        completedLOD: [DistantLODBuildResult]
    ) -> Bool {
        guard streamer.interiorScene != nil else { return false }
        if streamer.props.integrateActorProps() {
            streamer.sink(streamer.props.viewScene(), nil)
        }
        streamer.coverage.discardDistantLOD(completedLOD)
        streamer.runtimeStates.dispatchInteriorRebuildIfNeeded()
        return true
    }

    public func nearestDoor(in scene: CellScene, to position: SIMD3<Float>) -> PlacedDoor? {
        scene.doors
            .filter { simd_distance($0.position, position) <= CellStreamer.doorActivationRadius }
            .min { lhs, rhs in
                simd_distance_squared(lhs.position, position)
                    < simd_distance_squared(rhs.position, position)
            }
    }

    @discardableResult
    public func requestDoorTransition(_ door: PlacedDoor?, fade: DoorFade = .none) -> Bool {
        guard let door else { return false }
        return request(from: door.reference, fade: fade, isRandomDoor: door.destination == nil)
    }

    /// Goes through any door REFR in the load order, resident or not. A
    /// console-style teleport into an interior enters through its door, or names the
    /// interior CELL itself when no door leads in.
    @discardableResult
    public func requestDoorTransition(from sourceDoor: FormID, fade: DoorFade = .none) -> Bool {
        request(from: sourceDoor, fade: fade, isRandomDoor: false)
    }

    private func request(from sourceDoor: FormID, fade: DoorFade, isRandomDoor: Bool) -> Bool {
        abandonInteriorRebuild()
        guard streamer.transitionInFlight == nil else { return false }
        streamer.transitionInFlight = sourceDoor
        streamer.doorState.doorTransitionHold = 0
        streamer.doorState.doorTransitionWait = 0
        // The runner builds a door once at a time, so a build given up earlier answers this.
        streamer.doorState.abandonedDoors.remove(sourceDoor)
        // Built against the live store, so a changed interior comes back changed.
        streamer.runner.enqueueDoorTransition(from: sourceDoor, state: streamer.stateSource())
        streamer.doorState.randomDoorFade = isRandomDoor ? fade : nil
        if !isRandomDoor {
            streamer.events.onDoorTransitionStarted?(fade)
        }
        return true
    }

    /// Gives up a rebuild of the interior the player now leaves. Its late result is dropped,
    /// so it neither blocks a door nor brings the interior back.
    func abandonInteriorRebuild() {
        guard streamer.interiorRebuildInFlight, let door = streamer.transitionInFlight
        else { return }
        streamer.interiorRebuildInFlight = false
        streamer.transitionInFlight = nil
        streamer.doorState.abandonedDoors.insert(door)
    }

    /// Drops the interior and shows the resident exterior again at `camera`,
    /// for a teleport out that uses no door. The grid then follows the camera.
    public func leaveInterior(camera: SceneCamera) {
        guard let previous = streamer.interiorScene else { return }
        abandonInteriorRebuild()
        streamer.hasSeededCamera = true
        streamer.interiorScene = nil
        streamer.doorState.interiorSourceDoor = nil
        streamer.interiorMutationSequence = 0
        streamer.residents.updateInteractionTarget(ray: nil)
        streamer.triggers.emitCellDetached(previous)
        streamer.coverage.evictUnused(previous.assets)
        streamer.sink(streamer.props.viewScene(), camera)
        streamer.ambience.invalidateAmbienceContext()
        streamer.ambience.invalidateMusicContext()
    }

    private func emitDoorMotion(
        _ phase: InteractionAnimationPhase,
        interaction: PlacedInteraction?
    ) {
        guard let interaction else { return }
        streamer.events.onInteractionAnimation?(InteractionAnimationEvent(
            interaction: interaction,
            phase: phase
        ))
    }

    /// Swaps in a built door destination.
    /// - Parameters:
    ///   - sourceDoor: kept for an interior, so a world-state change can rerun it.
    ///   - isRebuild: true for such a rerun; no camera is passed, so the player stays put.
    public func apply(
        transition: DoorTransition,
        sourceDoor: FormID? = nil,
        isRebuild: Bool = false
    ) {
        streamer.residents.updateInteractionTarget(ray: nil)
        let camera = isRebuild
            ? nil
            : SceneCamera.teleport(placement: transition.destinationPlacement)
        streamer.hasSeededCamera = streamer.hasSeededCamera || camera != nil
        switch transition.scene.location {
        case .interior:
            let previous = streamer.interiorScene
            streamer.interiorScene = transition.scene
            emitSkyRegion(of: transition.scene)
            streamer.doorState.interiorSourceDoor = sourceDoor ?? streamer.doorState
                .interiorSourceDoor
            // A rebuild re-enters the same interior, so its scripts stay
            // attached; only a player-driven move retires the old cell.
            if let previous {
                if !isRebuild {
                    streamer.triggers.emitCellDetached(previous)
                }
                streamer.coverage.evictUnused(previous.assets)
            }
            streamer.triggers.emitCellAttached(transition.scene, firstIntegration: !isRebuild)
            streamer.sink(streamer.props.viewScene(), camera)
        case let .exterior(coordinate):
            let previousInterior = streamer.interiorScene
            streamer.interiorScene = nil
            streamer.doorState.interiorSourceDoor = nil
            streamer.interiorMutationSequence = 0
            // The runner already builds in the destination worldspace.
            if
                let worldspace = transition.worldspaceEditorID,
                worldspace != streamer.worldspaceEditorID
            {
                streamer.switchExterior(
                    to: worldspace, at: transition.destinationPlacement.position
                )
            }
            let replaced = streamer.composition.setCell(transition.scene, at: coordinate)
            streamer.core.seedResident(coordinate)
            if let previousInterior {
                streamer.triggers.emitCellDetached(previousInterior)
                streamer.coverage.evictUnused(previousInterior.assets)
            }
            // `replaced` is the same cell rebuilt at the same coordinate, so
            // the attach below reconciles it; detaching first would retire
            // instances the attach immediately recreates.
            if let replaced {
                streamer.coverage.evictUnused(replaced.assets)
            }
            streamer.triggers.emitCellAttached(transition.scene, firstIntegration: !isRebuild)
            streamer.sink(streamer.props.viewScene(), camera)
        case nil:
            CellStreamer.logger.warning("[WARNING] door destination scene has no CELL identity")
        }
        // A scene swap changes the ambience context even when the key matches
        // (e.g. re-entering the same interior); force a re-emit next tick.
        streamer.ambience.invalidateAmbienceContext()
        streamer.ambience.emitAmbienceContextIfNeeded()
        streamer.ambience.invalidateMusicContext()
        streamer.ambience.emitMusicContextIfNeeded()
    }

    /// An interior with a sky and an `XCCM` region hands that region to the weather; without
    /// one the weather keeps the outdoor region (docs/skyrim/sky/modes.md).
    private func emitSkyRegion(of scene: CellScene) {
        guard let region = scene.skyRegion, streamer.events.lastEmittedRegions != [region] else {
            return
        }
        streamer.events.lastEmittedRegions = [region]
        streamer.events.onCenterRegionsChanged?([region])
    }
}
