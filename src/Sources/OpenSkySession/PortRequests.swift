// Witnesses for the port requirements that take one request value.

import OpenSkyAIPackages
public import OpenSkySessionInterface
public import OpenSkyWorld
public import OpenSkyWorldInterface

extension CellStreamer.ActorSteps {
    @discardableResult
    public func moveActor(_ request: ActorMoveRequest) -> NPCMoveCommandResult {
        let result = moveActor(
            request.actor, to: request.point, staticVia: request.staticVia, gait: request.gait,
            runSlowdown: request.runSlowdown, walkRunBlend: request.walkRunBlend,
            targetSpace: request.targetSpace, isCombat: request.isCombat,
            endTolerance: request.endTolerance, goalRadius: request.goalRadius,
            asksFacing: request.asksFacing, limits: request.limits
        )
        npcMovement.setHardBraking(request.brakesHard, of: request.actor)
        return result
    }

    @discardableResult
    public func repaceActor(_ request: ActorMoveRequest) -> Bool {
        let kept = npcMovement.repace(
            request.actor, to: request.point, gait: request.gait,
            walkRunBlend: request.walkRunBlend
        )
        if kept {
            npcMovement.setHardBraking(request.brakesHard, of: request.actor)
        }
        return kept
    }
}
