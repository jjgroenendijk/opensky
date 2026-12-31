// The actors that turn on the spot, and the rate that is left when a walk or a turn ends
// (docs/skyrim/ai/path-animations.md#the-normal-turn).

public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMovementRuntime {
    /// Turns one actor on the spot towards a world point and holds it there. Its walk stops
    /// first, because one owner has the yaw at a time. An actor that already looks there
    /// does nothing.
    public mutating func face(_ start: NPCFaceStart) {
        let actor = start.actor
        guard ridden[actor] == nil, slides[actor] == nil else { return }
        // A fighter goes on with its walk and turns its face.
        guard !faceWalk(of: actor, on: start.target) else { return }
        stop(actor)
        if var hold = facings[actor] {
            hold.aim(start)
            hold.pathEnd = hold.pathEnd ?? takePathEnd(of: hold)
            facings[actor] = hold
            return
        }
        let settled = parked[actor]?.readout
        var hold = NPCFacingHold(
            start: start,
            feetPosition: settled?.feetPosition ?? start.placement.position,
            yaw: settled?.yaw ?? NPCYawMath.yaw(fromHeading: start.placement.rotation.z),
            drawnPlacement: drawnPlacement(of: actor)
        )
        guard !hold.isSettled else { return }
        hold.turnRate = turnRate
        hold.pathEnd = takePathEnd(of: hold)
        facings[actor] = hold
    }

    /// The turn a walk chose on its way, when `hold` turns to the facing it was chosen for.
    private mutating func takePathEnd(of hold: NPCFacingHold) -> NPCPathEndTurn? {
        guard hold.phase == .unchecked, let end = pathEnds.removeValue(forKey: hold.actor) else {
            return nil
        }
        return hold.isAimed(at: end.yaw) ? end : nil
    }

    /// Whether the turn of `actor` to `yaw` is over; nil when it makes none.
    public func hasTurned(_ actor: ReferenceKey, to yaw: Float) -> Bool? {
        guard let hold = facings[actor], hold.isAimed(at: yaw) else { return nil }
        return hold.isDone
    }

    /// Whether `actor` still turns to a heading.
    public func isTurning(_ actor: ReferenceKey) -> Bool {
        facings[actor].map { !$0.isDone } ?? false
    }

    /// The actor stands at its goal and needs no turn there.
    public mutating func dropPathEnd(of actor: ReferenceKey) {
        pathEnds[actor] = nil
    }

    /// Releases a hold. The actor keeps the bearing it reached, and the rest of its turn rate
    /// runs out.
    ///
    /// - Returns: true when there was a hold to release.
    @discardableResult
    public mutating func releaseFacing(_ actor: ReferenceKey) -> Bool {
        guard var hold = facings.removeValue(forKey: actor) else { return false }
        if hold.letGo() {
            facings[actor] = hold
        } else {
            park(hold)
        }
        return true
    }

    private mutating func park(_ hold: NPCFacingHold) {
        parked[hold.actor] = NPCParkedMovement(
            readout: hold.readout, transform: hold.transform, formID: hold.formID,
            scale: hold.scale, drawnPlacement: hold.authoredPlacement
        )
        onPersist?(hold.persistence(reason: .turn))
    }

    /// Lets the turn rate run out of an actor that just stopped.
    mutating func coast(_ actor: ReferenceKey, with controller: AngleController) {
        guard abs(controller.rate) >= AngleController.deadZone, let rest = parked[actor] else {
            return
        }
        facings[actor] = NPCFacingHold(coasting: rest, controller: controller)
    }

    /// Moves a hold that has turned with its actor's root motion. False while it turns.
    public mutating func shiftFacing(
        of actor: ReferenceKey, by displacement: SIMD2<Float>, turning turn: Float
    ) -> Bool {
        guard facings[actor]?.isSettled == true else { return false }
        facings[actor]?.shift(by: displacement, turning: turn)
        return true
    }

    mutating func advanceFacings(by frameTime: Float, world: NPCMovementWorld) {
        for key in facings.keys.sorted() {
            guard var hold = facings[key], !hold.isSettled else { continue }
            hold.advance(
                by: frameTime, speeds: world.movementSpeeds(key), hooks: world.pathClips
            )
            carry(&hold, frameTime: frameTime, world: world)
            onDrive?(NPCLocomotionDriveUpdate(actor: key, intent: .still, gait: .walk))
            facings[key] = hold
            guard hold.isSettled else { continue }
            clipBodies[key] = nil
            if hold.isCoasting {
                facings[key] = nil
                park(hold)
            } else {
                onPersist?(hold.persistence(reason: .turn))
            }
        }
    }

    /// Moves the actor by the step of its clip, through its body on the ground.
    private mutating func carry(
        _ hold: inout NPCFacingHold, frameTime: Float, world: NPCMovementWorld
    ) {
        let step = hold.clipStep
        guard step != .zero, frameTime > 0 else { return }
        let key = hold.actor
        guard
            var body = clipBodies[key] ?? world.standingBody?(key, hold.feetPosition, hold.scale)
        else {
            hold.feetPosition += SIMD3(step.x, step.y, 0)
            return
        }
        body.update(
            frameTime: frameTime, yaw: hold.yaw, sampleGround: world.sampleGround,
            collisionQuery: world.collisionQuery(for: key)
        ) { state in
            var plan = LocomotionStepPlan()
            plan.horizontalDisplacement = step / frameTime * state.dt
            return plan
        }
        hold.feetPosition = body.feetPosition
        clipBodies[key] = body
    }

    /// Lets the clip set go of each actor that no longer waits for it or plays from it.
    mutating func releaseUnusedClips(world: NPCMovementWorld) {
        var holders = Set(movers.filter(\.value.usesClipSet).keys)
        holders.formUnion(facings.filter(\.value.usesClipSet).keys)
        holders.formUnion(pathEnds.filter { $0.value.choice != .normalTurn }.keys)
        for actor in clipHolders.subtracting(holders).sorted() {
            world.pathClips?.release(actor)
        }
        clipHolders = holders
        clipBodies = clipBodies.filter { facings[$0.key] != nil }
    }
}
