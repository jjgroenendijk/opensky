// A walker plans round the standing actors ahead of it, and fails its path when other
// actors' bodies hold it for too long. See docs/engine/navigation.md#blocked-walks.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// Space between two bodies that still counts as touching, world units.
    static let contactMargin: Float = 8

    mutating func avoidActors(
        frameTime: Float, world: NPCMovementWorld, emissions: inout NPCMoverEmissions
    ) {
        let feet = controller.feetPosition
        let flat = SIMD2(feet.x, feet.y)
        let remaining = path.waypoints.dropFirst(waypointIndex).map { SIMD2($0.x, $0.y) }
        let speed = lastStep.map(\.speed) ?? 0
        let blocked = isBlockedByActors(at: flat)
        let ahead = NPCActorAvoidance.ahead(
            on: remaining,
            from: NPCNeighbour(key: actor, position: flat, radius: capsule.radius, speed: speed),
            neighbours: neighbours
        )
        let zones = NPCActorAvoidance.zones(round: ahead, feetHeight: feet.z)
        if !Set(ahead.map(\.key)).isSubset(of: avoidedActors) {
            avoidedActors.formUnion(ahead.map(\.key))
            if !replacePath(avoiding: zones, world: world, emissions: &emissions) {
                state = .moving
            }
            return
        }
        secondsBlockedByActors = blocked ? secondsBlockedByActors + max(frameTime, 0) : 0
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
                options: NPCPathOptions(
                    opensDoors: opensDoors, avoidsRoads: avoidsRoads, water: water, doors: doors,
                    avoidZones: zones
                )
            )
        else { return false }
        path = replacement
        waypointIndex = 0
        legStart = controller.feetPosition
        state = .moving
        bestWaypointDistance = .greatestFiniteMagnitude
        secondsWithoutProgress = 0
        secondsBlockedByActors = 0
        advancePastReachedWaypoints(emissions: &emissions)
        return true
    }

    /// The last step moved less than a tenth of what it asked, and a body touches the
    /// walker in the direction it asked to go.
    func isBlockedByActors(at feet: SIMD2<Float>) -> Bool {
        guard let step = lastStep, simd_length(step.wanted) > 0 else { return false }
        let moved = simd_length(SIMD2(step.moved.x, step.moved.y))
        guard moved < simd_length(step.wanted) * 0.1 else { return false }
        return neighbours.contains { neighbour in
            let offset = neighbour.position - feet
            return simd_length(offset) < capsule.radius + neighbour.radius + Self.contactMargin
                && simd_dot(offset, step.wanted) > 0
        }
    }
}
