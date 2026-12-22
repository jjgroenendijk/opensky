// A walker plans round the actors it watches, and fails its path when the velocity-obstacle
// steering holds it for too long. See docs/skyrim/ai/navigation.md#blocked-walks.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    mutating func avoidActors(
        frameTime: Float, world: NPCMovementWorld, emissions: inout NPCMoverEmissions
    ) {
        let feet = controller.feetPosition
        let line = [feet] + path.waypoints.dropFirst(waypointIndex)
        let left = zip(line, line.dropFirst()).reduce(Float(0)) { sum, leg in
            sum + simd_distance(SIMD2(leg.0.x, leg.0.y), SIMD2(leg.1.x, leg.1.y))
        }
        let half = avoidanceHalfSize
        guard left > capsule.radius / 2 else { return }
        let watched = NPCActorAvoidance.watched(
            from: SIMD2(feet.x, feet.y), speed: lastStep.map(\.speed) ?? 0, halfLength: half.y,
            neighbours: neighbours
        )
        let zoned = usesVelocityObstacles
            ? watched.filter(NPCActorAvoidance.isStanding) : watched
        let zones = NPCActorAvoidance.zones(round: zoned, feetHeight: feet.z)
        let blocking = watched.filter {
            NPCActorAvoidance.isInTheWay($0, along: line, halfWidth: half.x)
        }
        avoidance.keepOnly(Set(watched.map(\.key)))
        let needsPlan = avoidance.needsPlan(
            watched: watched, blocking: Set(blocking.map(\.key)),
            usesVelocityObstacles: usesVelocityObstacles, frameTime: frameTime
        )
        if needsPlan, left > half.y {
            avoidance.notePlan(round: zoned)
            if !replacePath(avoiding: zones, world: world, emissions: &emissions) {
                finish(.gaveUp, reason: .giveUp, emissions: &emissions)
            }
            return
        }
        // Only the velocity-obstacle steering counts blocked time; without it a walker is
        // never failed for being held by others.
        guard usesVelocityObstacles else {
            secondsBlockedByActors = 0
            return
        }
        guard secondsBlockedByActors > NPCActorAvoidance.blockedLimit else { return }
        guard repathCount == 0 else {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
            return
        }
        repathCount = 1
        if !replacePath(avoiding: zones, world: world, emissions: &emissions) {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
        }
    }

    /// Half the width and half the length of the walker's box, each at least 16.
    private var avoidanceHalfSize: SIMD2<Float> {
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
        guard
            let replacement = world.newPath(
                from: controller.feetPosition, to: path.target, radius: capsule.radius,
                options: WalkReads(owner: self).pathOptions(avoiding: zones)
            )
        else { return false }
        path = replacement
        pathPlace = NavmeshPathPlace(
            start: controller.feetPosition, waypoints: path.waypoints
        )
        waypointIndex = 0
        startTurn = .unchecked
        state = .moving
        bestWaypointDistance = .greatestFiniteMagnitude
        secondsWithoutProgress = 0
        secondsBlockedByActors = 0
        advancePastReachedWaypoints(emissions: &emissions)
        // A new path that starts at the walker's feet may hold no waypoint left to walk.
        if waypointIndex >= path.waypoints.count {
            finish(.arrived, reason: .arrival, emissions: &emissions)
        }
        return true
    }
}
