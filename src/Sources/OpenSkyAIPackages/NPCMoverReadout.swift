// Transform, draw delta, readout and persistence projections for one mover.

import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

extension NPCMover {
    public var transform: ReferenceTransformOverride {
        transform(at: controller.feetPosition)
    }

    /// Between the last two fixed steps, as the player is drawn. The last step alone
    /// jumps when a frame holds one step and the next holds three.
    var drawnTransform: ReferenceTransformOverride {
        transform(at: controller.drawnFeetPosition)
    }

    private func transform(at feet: SIMD3<Float>) -> ReferenceTransformOverride {
        ReferenceTransformOverride(
            position: feet,
            rotation: SIMD3(
                authoredPlacement.rotation.x + tilt.pitch,
                authoredPlacement.rotation.y + tilt.roll,
                NPCYawMath.heading(fromYaw: yaw)
            ),
            scale: scale
        )
    }

    public var instanceDelta: float4x4 {
        WalkReads(owner: self).instanceDelta
    }

    /// Moving along its heading at its gait's speed, toward the next waypoint.
    /// The gait speed, the feet, and every waypoint not yet reached. Nil when not moving.
    public var pathAhead: (speed: Float, points: [SIMD3<Float>])? {
        guard state == .moving, path.waypoints.indices.contains(waypointIndex) else { return nil }
        return (speed(of: gait), [controller.feetPosition] + path.waypoints[waypointIndex...])
    }

    public var motionFacts: ReferenceMotionFacts {
        let transform = transform
        let target = state == .moving && path.waypoints.indices.contains(waypointIndex)
            ? path.waypoints[waypointIndex] : nil
        let gaitSpeed = speed(of: gait)
        let heading = transform.rotation.z
        return ReferenceMotionFacts(
            position: transform.position,
            rotation: transform.rotation,
            velocity: SIMD3(sin(heading), cos(heading), 0) * (target == nil ? 0 : gaitSpeed),
            pathTarget: target,
            pathTargetSpeed: gaitSpeed,
            pathTurnSpeed: turnRate
        )
    }

    public var readout: NPCMovementReadout {
        readout(as: state)
    }

    /// The same readout with the state overridden, for a mover the crowd
    /// registry stopped rather than one that ran to its own conclusion.
    public func readout(as state: NPCMovementState) -> NPCMovementReadout {
        var readout = NPCMovementReadout(
            actor: actor,
            state: state,
            feetPosition: controller.feetPosition,
            yaw: yaw,
            waypointIndex: min(waypointIndex, path.waypoints.count),
            waypointCount: path.waypoints.count,
            gait: gait,
            repathCount: repathCount
        )
        readout.nextWaypoint = path.waypoints.indices.contains(waypointIndex)
            ? path.waypoints[waypointIndex] : nil
        readout.target = path.target
        readout.doorsAhead = path.doorCrossings.filter { $0.waypointIndex >= waypointIndex }
            .map(\.door)
        readout.lastStep = lastStep
        readout.steering = NPCSteeringReadout(
            usesVelocityObstacles: usesVelocityObstacles, heading: steeredHeading,
            blockedSeconds: secondsBlockedByActors
        )
        return readout
    }

    public func persistence(reason: NPCMovementSettleReason) -> NPCMovementPersistence {
        NPCMovementPersistence(
            actor: actor, transform: transform, cell: currentCell, reason: reason
        )
    }
}
