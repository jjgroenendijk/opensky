// Turning a standing resident actor (docs/skyrim/ai/path-animations.md#turns-on-the-spot).

import OpenSkyAIPackages
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellStreamer.ActorSteps {
    /// The allowed error of a turn toward a speaker, a trespasser, or a look target.
    static let faceToleranceDegrees: Float = 5

    /// Turns a resident actor towards a world point, from where it stands now.
    @discardableResult
    public func faceActor(
        _ actor: ReferenceKey, towards point: SIMD3<Float>, toleranceDegrees: Float? = nil
    ) -> Bool {
        face(
            actor, towards: point,
            tolerance: MatrixMath.radians(
                fromDegrees: toleranceDegrees ?? Self.faceToleranceDegrees
            ),
            pace: .plain
        )
    }

    private func face(
        _ actor: ReferenceKey, towards point: SIMD3<Float>, tolerance: Float, pace: NPCTurnPace
    ) -> Bool {
        // A vehicle owns a rider's pose; the rider's seat idle sets where it looks.
        guard
            streamer.npcMovementState.carried[actor] == nil, !isDead(actor),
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
        start.angularTolerance = max(tolerance, NPCFacingHold.settleTolerance)
        start.pace = pace
        npcMovement.face(start)
        onNPCPosesChanged?(npcMovement.instanceDeltas())
        return true
    }

    /// Turns a standing actor to a heading (`angleZ`) and returns the turn still left: 0 once
    /// the turn is over, though it may end a little off the heading. A walking actor turns
    /// once it stops, so it reports the whole turn. Nil when it cannot turn.
    public func turnActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float,
        pace: NPCTurnPace
    ) -> Float? {
        guard
            streamer.npcMovementState.carried[actor] == nil, !isDead(actor),
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else { return nil }
        guard !npcMovement.isWalking(actor) else { return .pi }
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        let remaining = NPCYawMath.shortestTurn(from: standing.rotation.z, to: heading)
        if
            let isOver = npcMovement.hasTurned(actor, to: NPCYawMath.yaw(fromHeading: heading))
        {
            // The caller waits while more than the tolerance is left.
            return isOver ? 0 : max(abs(remaining), tolerance.nextUp)
        }
        guard abs(remaining) > tolerance else {
            npcMovement.dropPathEnd(of: actor)
            return remaining
        }
        let ahead = SIMD3(sin(heading), cos(heading), 0) * 100
        _ = face(
            actor, towards: standing.position + ahead, tolerance: tolerance, pace: pace
        )
        return remaining
    }

    public func isActorTurning(_ actor: ReferenceKey) -> Bool {
        npcMovement.isTurning(actor)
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
}
