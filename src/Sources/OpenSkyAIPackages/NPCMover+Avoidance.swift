// A walker plans round the actors ahead of it, and fails its path when the velocity-obstacle
// steering holds it for too long. See docs/skyrim/ai/navigation.md#blocked-walks.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    mutating func avoidActors(world: NPCMovementWorld, emissions: inout NPCMoverEmissions) {
        let feet = controller.feetPosition
        let flat = SIMD2(feet.x, feet.y)
        let remaining = path.waypoints.dropFirst(waypointIndex).map { SIMD2($0.x, $0.y) }
        let speed = lastStep.map(\.speed) ?? 0
        let ahead = NPCActorAvoidance.ahead(
            on: remaining,
            from: NPCNeighbour(key: actor, position: flat, radius: capsule.radius, speed: speed),
            neighbours: neighbours, includesMovers: !usesVelocityObstacles
        )
        let zones = NPCActorAvoidance.zones(round: ahead, feetHeight: feet.z)
        if !Set(ahead.map(\.key)).isSubset(of: avoidedActors) {
            avoidedActors.formUnion(ahead.map(\.key))
            if !replacePath(avoiding: zones, world: world, emissions: &emissions) {
                state = .moving
            }
            return
        }
        // Only the velocity-obstacle steering counts blocked time; without it a walker is
        // never failed for being held by others.
        guard usesVelocityObstacles else {
            secondsBlockedByActors = 0
            return
        }
        let left = zip([flat] + remaining, remaining).reduce(Float(0)) {
            $0 + simd_distance($1.0, $1.1)
        }
        guard
            secondsBlockedByActors > NPCActorAvoidance.blockedLimit, left > capsule.radius / 2
        else { return }
        guard repathCount == 0 else {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
            return
        }
        repathCount = 1
        if !replacePath(avoiding: zones, world: world, emissions: &emissions) {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
        }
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
