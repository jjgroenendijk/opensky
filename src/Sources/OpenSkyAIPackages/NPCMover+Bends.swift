// How a walker slows down before a bend that is too tight for its turn speed. See
// docs/skyrim/ai/following-a-path.md#slowing-in-bends.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated struct NPCBendSpeed: Equatable, Sendable {
    /// The limit is never below this share of the walk speed.
    static let leastWalkShare: Float = 0.75
    /// The share of the movement type's turn speed that a walk uses; a run uses twice as much.
    static let walkTurnShare: Float = 0.5

    /// The turn speed in radians a second, and the seconds to reach it.
    var turnRate: Float
    var turnSeconds: Float
    var deceleration: Float

    /// How far ahead a walker looks at `speed`: as far as it needs to stop.
    func reach(at speed: Float) -> Float {
        speed * speed / (2 * deceleration)
    }

    /// The highest speed now for a walker at `speed` before `bends`.
    func limit(at speed: Float, before bends: [(radius: Float, distance: Float)]) -> Float {
        bends.reduce(.infinity) { limit, bend in
            let inBend = bend.radius * turnRate
            guard inBend.isFinite else { return limit }
            if speed > inBend, speed - inBend < deceleration * turnSeconds {
                return min(limit, inBend + deceleration * turnSeconds)
            }
            return min(
                limit, (inBend * inBend + 2 * deceleration * bend.distance).squareRoot()
            )
        }
    }
}

extension NPCMover {
    /// `speed`, or less before a bend.
    func speedInBends(_ speed: Float) -> Float {
        guard
            !isSwimming, !brakesAtEnd, let ramp = currentRamp, deceleration > 0,
            let speeds = movementSpeeds.speeds
        else { return speed }
        let full = speeds.rotateWhileMovingRun ?? speeds.rotateInPlaceRun
        guard full > 0 else { return speed }
        let running: Float = preferredGait == .run || preferredGait == .sprint ? 1 : 0
        let blend = movementSpeeds.canRun ? simd_clamp(walkRunBlend ?? running, 0, 1) : 0
        let turnRate = full * NPCBendSpeed.walkTurnShare * (1 + blend)
        let bend = NPCBendSpeed(
            turnRate: turnRate,
            turnSeconds: turnRate / AngleController.acceleration(
                rate: raceRamp.turnController.rate, turnRate: full,
                time: ramp.angularAccelerationTime
            ),
            deceleration: deceleration
        )
        let limit = bend.limit(
            at: raceRamp.speed, before: follower.bends(within: bend.reach(at: raceRamp.speed))
        )
        return min(speed, max(limit, self.speed(of: .walk) * NPCBendSpeed.leastWalkShare))
    }
}
