// Witnesses for the port requirements that take one request value.

public import OpenSkySessionInterface
public import OpenSkyWorld
public import OpenSkyWorldInterface

extension CellStreamer.ActorSteps {
    @discardableResult
    public func moveActor(_ request: ActorMoveRequest) -> NPCMoveCommandResult {
        moveActor(
            request.actor, to: request.point, staticVia: request.staticVia, gait: request.gait,
            runSlowdown: request.runSlowdown, walkRunBlend: request.walkRunBlend,
            targetInterior: request.targetInterior, isCombat: request.isCombat
        )
    }
}
