// A walker plans round the actors ahead of it, and fails its path when the velocity-obstacle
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
        let flat = SIMD2(feet.x, feet.y)
        let remaining = path.waypoints.dropFirst(waypointIndex).map { SIMD2($0.x, $0.y) }
        let line = [flat] + remaining
        let left = zip(line, remaining).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        guard left > capsule.radius / 2 else { return }
        let speed = lastStep.map(\.speed) ?? 0
        let ahead = NPCActorAvoidance.ahead(
            on: remaining,
            from: NPCNeighbour(key: actor, position: flat, radius: capsule.radius, speed: speed),
            neighbours: neighbours
        )
        let zoned = usesVelocityObstacles
            ? ahead.filter(NPCActorAvoidance.isStanding) : ahead
        let zones = NPCActorAvoidance.zones(round: zoned, feetHeight: feet.z)
        let blocking = ahead.filter {
            NPCActorAvoidance.isInTheWay($0, along: line, walkerRadius: capsule.radius)
        }
        avoidance.keepOnly(Set(neighbours.map(\.key)))
        let needsPlan = avoidance.needsPlan(
            ahead: ahead, blocking: Set(blocking.map(\.key)),
            usesVelocityObstacles: usesVelocityObstacles, frameTime: frameTime
        )
        if needsPlan {
            avoidance.notePlan(round: zoned)
            planRoundActors(zones: zones, world: world, emissions: &emissions)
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

    /// Plans round the actors ahead, and walks on along the old path when no other is found.
    /// The stuck time runs on, or a walker that plans every second would never be stuck.
    private mutating func planRoundActors(
        zones: [NavigationAvoidZone], world: NPCMovementWorld,
        emissions: inout NPCMoverEmissions
    ) {
        let stuckSeconds = secondsWithoutProgress
        guard replacePath(avoiding: zones, world: world, emissions: &emissions) else {
            state = .moving
            return
        }
        guard state == .moving else { return }
        secondsWithoutProgress = stuckSeconds
        bestWaypointDistance = simd_distance(
            controller.feetPosition, path.waypoints[waypointIndex]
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
