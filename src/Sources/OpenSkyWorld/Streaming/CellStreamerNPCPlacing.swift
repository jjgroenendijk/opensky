// The held pose of an actor when something other than its own walk decides where it stands: a
// script's move, its off-screen schedule, or its cell leaving and coming back.

import OpenSkyAIPackages
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

extension CellStreamer.ActorSteps {
    /// Stands `actor` at a place the world state already holds. Its walk ends there, not where
    /// it was (docs/skyrim/scripting/papyrus-moveto.md#other-actors). Call it after the write.
    public func placeMovedActor(
        _ actor: ReferenceKey, at transform: ReferenceTransformOverride
    ) {
        guard npcMovement.riddenHold(of: actor) == nil else { return }
        bindNPCMovementCallbacks()
        let walk = haltWithoutWrite(actor)
        guard let cell = streamer.residents.cellLocation(of: actor) else {
            forgetPose(of: actor)
            return
        }
        placeStandingActor(actor, at: transform)
        // The build that holds the write draws the actor there itself.
        streamer.npcMovementState.unbakedRests[actor, default: []].append(NPCUnbakedRest(
            sequence: streamer.stateSource().sequence, placement: transform.placement,
            drawingCell: cell
        ))
        if let walk {
            onNPCMovementPersist?(NPCMovementPersistence(
                actor: actor, transform: transform, cell: walk.cell, reason: .halt
            ))
        }
    }

    /// Ends the walk of an actor that no loaded cell holds any more. Returns where it was, or
    /// nil when it did not walk.
    public func haltDepartedActor(_ actor: ReferenceKey) -> SIMD3<Float>? {
        guard npcMovement.riddenHold(of: actor) == nil else { return nil }
        bindNPCMovementCallbacks()
        return haltWithoutWrite(actor)?.transform.position
    }

    /// An actor whose cell is loaded again stands where the build of that cell drew it. An old
    /// build still needs the held pose.
    public func standArrivedActor(_ actor: ReferenceKey) {
        let cell = streamer.residents.cellLocation(of: actor)
        let isOldBuild = streamer.npcMovementState.unbakedRests[actor]?
            .contains { $0.drawingCell == cell } == true
        guard
            !isOldBuild, npcMovement.riddenHold(of: actor) == nil,
            streamer.npcMovementState.carried[actor] == nil
        else { return }
        forgetPose(of: actor)
        onNPCPosesChanged?(npcMovement.instanceDeltas())
    }

    @discardableResult
    func haltWithoutWrite(_ actor: ReferenceKey) -> NPCMovementPersistence? {
        let held = streamer.npcMovementState.heldRests
        streamer.npcMovementState.heldRests = []
        npcMovement.stop(actor)
        let walk = streamer.npcMovementState.heldRests?.last
        streamer.npcMovementState.heldRests = held
        return walk
    }

    private func forgetPose(of actor: ReferenceKey) {
        npcMovement.drop(actor)
        streamer.npcMovementState.unbakedRests[actor] = nil
    }
}
