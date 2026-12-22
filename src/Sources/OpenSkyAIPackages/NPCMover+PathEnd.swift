// How a walker slows down before the end of a static path and brakes past it, and when a
// navmesh walker counts as off its path. See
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
    static func topSpeed(distance: Float, deceleration: Float) -> Float {
        (endSpeed * endSpeed + 2 * max(deceleration, 0) * max(distance, 0)).squareRoot()
    }

    /// The flat distance of `feet` from the stretch between two path points.
    static func distance(
        of feet: SIMD3<Float>, from start: SIMD3<Float>, to end: SIMD3<Float>
    ) -> Float {
        let origin = SIMD2(start.x, start.y)
        let span = SIMD2(end.x, end.y) - origin
        let offset = SIMD2(feet.x, feet.y) - origin
        let length = simd_length_squared(span)
        let along = length > 0 ? min(max(simd_dot(offset, span) / length, 0), 1) : 0
        return simd_distance(offset, span * along)
    }
}

extension NPCMover {
    /// The speed a static walker may still have with the rest of its curve ahead; 0 past the
    /// end line. A walker without ramps has no deceleration, so nothing holds it before the end.
    func speedAtPathEnd(_ speed: Float) -> Float {
        guard !brakesAtEnd else { return 0 }
        guard followsStaticPath, !isSwimming, let ramp = currentRamp, let curve else {
            return speed
        }
        return min(speed, NPCPathEnd.topSpeed(
            distance: curve.remaining,
            deceleration: raceRamp.deceleration(ramp, run: self.speed(of: .run))
        ))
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

    /// A walker more than five radii from its path.
    var isOffPath: Bool {
        let from = waypointIndex > 0 ? path.waypoints[waypointIndex - 1] : pathStart
        let distance = NPCPathEnd.distance(
            of: controller.feetPosition, from: from, to: path.waypoints[waypointIndex]
        )
        return distance > NPCPathEnd.offPathRadii * (longBody?.endRadius ?? capsule.radius)
    }

    /// Drops the path and asks for a new one to the same goal; the walk fails without one.
    mutating func leavePath(world: NPCMovementWorld, emissions: inout NPCMoverEmissions) {
        if !replacePath(avoiding: [], world: world, emissions: &emissions) {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
        }
    }
}
