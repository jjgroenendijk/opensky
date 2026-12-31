// A walker plans round the actors it watches, and fails its path when the velocity-obstacle
// steering holds it for too long. See docs/skyrim/ai/navigation.md#blocked-walks.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// True when the walker asked for a new path round the actors it watches.
    mutating func avoidActors(
        frameTime: Float, world: NPCMovementWorld, emissions: inout NPCMoverEmissions
    ) -> Bool {
        let feet = controller.feetPosition
        let line = [feet] + path.waypoints.dropFirst(waypointIndex)
        let half = avoidanceHalfSize
        guard pathLeft > half.y else { return false }
        let watched = NPCActorAvoidance.watched(
            from: SIMD2(feet.x, feet.y), speed: lastStep.map(\.speed) ?? 0, halfLength: half.y,
            neighbours: avoidableNeighbours
        )
        let rank = rank(wanting: speed(of: gait))
        let avoided = watched.filter { rank < Self.rank(of: $0) }
        let zoned = usesVelocityObstacles
            ? avoided.filter(NPCActorAvoidance.isStanding) : avoided
        let zones = NPCActorAvoidance.zones(round: zoned, feetHeight: feet.z)
        let blocking = avoided.filter {
            NPCActorAvoidance.isInTheWay($0, along: line, halfWidth: half.x)
        }
        avoidance.keepOnly(Set(watched.map(\.key)))
        let needsPlan = avoidance.needsPlan(
            watched: watched, blocking: Set(blocking.map(\.key)),
            usesVelocityObstacles: usesVelocityObstacles, frameTime: frameTime
        )
        if needsPlan {
            avoidance.notePlan(round: zoned)
            if !replacePath(avoiding: zones, world: world, emissions: &emissions) {
                fail(.noPath, emissions: &emissions)
            }
            return true
        }
        // Only the velocity-obstacle steering counts blocked time; without it a walker is
        // never failed for being held by others.
        guard usesVelocityObstacles else {
            secondsBlockedByActors = 0
            return false
        }
        guard secondsBlockedByActors > NPCActorAvoidance.blockedLimit else { return false }
        if isAtGoal {
            finish(.arrived, reason: .arrival, emissions: &emissions)
        } else {
            fail(.heldByActors, emissions: &emissions)
        }
        return false
    }

    /// Half the width and half the length of the walker's box, each at least 16.
    var avoidanceHalfSize: SIMD2<Float> {
        simd_max(
            halfSize ?? SIMD2(repeating: capsule.radius),
            SIMD2(repeating: NPCActorAvoidance.minimumHalfSize)
        )
    }

    /// Plans a new path to the same target round `zones`. False, with the walk waiting
    /// for a repath, when the search finds none.
    mutating func replacePath(
        avoiding zones: [NavigationAvoidZone], world: NPCMovementWorld,
        emissions: inout NPCMoverEmissions
    ) -> Bool {
        state = .awaitingRepath
        requestStart = controller.feetPosition
        guard
            let replacement = world.newPath(WalkReads(owner: self).pathQuery(avoiding: zones))
        else { return false }
        path = replacement
        repathCount += 1
        follower = PathCurveFollower(
            start: controller.feetPosition, path: path, radius: follower.radius
        )
        waypointIndex = 0
        startTurn = .unchecked
        if case .loading = startMove {
            startMove = nil
            world.startMoves?.release(actor)
        }
        state = .moving
        stuckCheck.clear()
        secondsBlockedByActors = 0
        advancePastReachedWaypoints(emissions: &emissions)
        // A new path that starts at the walker's feet may hold no waypoint left to walk.
        if waypointIndex >= path.waypoints.count {
            endPath(emissions: &emissions)
        }
        return true
    }
}
