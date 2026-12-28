// The actor the player rides: its movement is held, steered, and released here.

import OpenSkyAIPackages
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellStreamer.ActorSteps {
    /// Takes a resident actor for the player to ride. Nil when it is not resident or a
    /// vehicle carries it.
    public func takeRiddenActor(_ actor: ReferenceKey) -> NPCRiddenHold? {
        hold(actor) { $0.takeRidden($1) }
    }

    /// Takes a living actor that falls. Its walk waits until `raiseFallenActor`.
    public func takeFallenActor(_ actor: ReferenceKey) -> NPCRiddenHold? {
        hold(actor) { $0.takeFallen($1) }
    }

    /// The actor is up again, so its walk goes on.
    public func raiseFallenActor(_ actor: ReferenceKey) {
        bindNPCMovementCallbacks()
        movers.holdingRests { npcMovement.raiseFallen(actor) }
    }

    private func hold(
        _ actor: ReferenceKey,
        _ take: (inout NPCMovementRuntime, NPCFaceStart) -> NPCRiddenHold
    ) -> NPCRiddenHold? {
        guard
            streamer.npcMovementState.carried[actor] == nil,
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else { return nil }
        bindNPCMovementCallbacks()
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        let hold = movers.holdingRests {
            take(&npcMovement, NPCFaceStart(
                actor: actor, formID: entry.formID, placement: standing.placement,
                scale: standing.scale, tilt: standing.tilt, target: standing.position
            ))
        }
        onNPCPosesChanged?(npcMovement.instanceDeltas())
        return hold
    }

    public func steerRiddenActor(
        _ actor: ReferenceKey, to feet: SIMD3<Float>, yaw: Float,
        flightAngles: SIMD2<Float>? = nil
    ) {
        bindNPCMovementCallbacks()
        let cell = movers.navigationCell(at: feet)
        movers.holdingRests {
            npcMovement.steerRidden(
                actor, to: feet, yaw: yaw, cell: cell, flightAngles: flightAngles
            )
        }
        onNPCPosesChanged?(npcMovement.instanceDeltas())
    }

    public func tiltRiddenActor(_ actor: ReferenceKey, to tilt: SIMD2<Float>) {
        npcMovement.tiltRidden(actor, to: tilt)
    }

    public func riddenHold(of actor: ReferenceKey) -> NPCRiddenHold? {
        npcMovement.riddenHold(of: actor)
    }

    @discardableResult
    public func releaseRiddenActor(_ actor: ReferenceKey) -> Bool {
        bindNPCMovementCallbacks()
        let released = movers.holdingRests { npcMovement.releaseRidden(actor) }
        onNPCPosesChanged?(npcMovement.instanceDeltas())
        return released
    }
}
