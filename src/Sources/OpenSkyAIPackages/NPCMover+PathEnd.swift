// How a walker slows down before the end of its path, how a static walker brakes past it, and
// when a navmesh walker counts as off its path. See
// docs/skyrim/ai/static-pathing-patrols.md#slowing-at-the-end and
// docs/skyrim/ai/navigation.md#off-the-path.

import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

/// The speeds at the end of a path, in units a second.
nonisolated enum NPCPathEnd {
    /// Below this speed a walker has stopped, and it reaches the end with it.
    static let endSpeed: Float = 5
    /// A stopped walker this near to the end has arrived.
    static let endDistance: Float = 1
    /// This many radii from its path, a walker is off it.
    static let offPathRadii: Float = 5

    /// The highest speed from which `deceleration` still slows to `endSpeed` in `distance`.
    static func topSpeed(
        distance: Float, deceleration: Float, endSpeed: Float = endSpeed
    ) -> Float {
        (endSpeed * endSpeed + 2 * max(deceleration, 0) * max(distance, 0)).squareRoot()
    }
}

extension NPCMover {
    /// The speed a walker may still have with the rest of its path ahead; 0 past a static
    /// path's end line. A walker without ramps has no deceleration, so nothing holds it.
    func speedAtPathEnd(_ speed: Float) -> Float {
        guard !brakesAtEnd else { return 0 }
        guard !isSwimming, let ramp = currentRamp else { return speed }
        return min(speed, NPCPathEnd.topSpeed(
            distance: distanceToStop,
            deceleration: raceRamp.deceleration(ramp, run: self.speed(of: .run)),
            endSpeed: brakeEndSpeed
        ))
    }

    /// The waypoints where the walk ends for a door or a jump.
    private var links: [Int] {
        path.doorCrossings.map(\.waypointIndex) + path.ledgeCrossings.map(\.waypointIndex)
    }

    /// The next waypoint the walker must reach itself: a door, a jump, or the end.
    var nextStop: Int {
        links.filter { $0 >= waypointIndex }.min() ?? path.waypoints.count - 1
    }

    /// The first waypoint after the last door or jump behind the walker.
    var legStart: Int {
        links.filter { $0 < waypointIndex }.max().map { $0 + 1 } ?? 0
    }

    /// How far a navmesh walker still goes along its path to where it must stop: the next door
    /// or jump link, or the end.
    private var distanceToStop: Float {
        let stop = nextStop
        if let left = follower.remaining(to: stop) {
            return left
        }
        // The nearest point lies past the stop, which the walker has not reached yet.
        let toStop = path.waypoints[stop] - controller.feetPosition
        return simd_length(SIMD2(toStop.x, toStop.y))
    }

    /// The ramp in force: a fighter that slows down brakes at the harder rate.
    var currentRamp: MovementRamp? {
        (brakesHard ? movementSpeeds.brakingRamp : nil) ?? movementSpeeds.ramp
    }

    /// True when a static walker crosses its end line too fast to have arrived.
    func mustBrake() -> Bool {
        followsStaticPath && !isSwimming && currentRamp != nil
            && waypointIndex == path.waypoints.count - 1
            && raceRamp.speed >= NPCPathEnd.endSpeed
    }

    /// A walker more than five radii from the nearest point it has found on its path.
    var isOffPath: Bool {
        follower.distance > NPCPathEnd.offPathRadii * follower.radius
    }

    /// Drops the path and asks for a new one to the same goal; the walk fails without one.
    mutating func leavePath(world: NPCMovementWorld, emissions: inout NPCMoverEmissions) {
        if !replacePath(avoiding: [], world: world, emissions: &emissions) {
            fail(.offPath, emissions: &emissions)
        }
    }
}
