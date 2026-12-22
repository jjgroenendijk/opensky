// How a mover's velocity reaches the wanted velocity in one frame: within the speeds and
// the turn it can reach, along a straight line in velocity space
// (docs/skyrim/formats/movement-types.md#acceleration).

import Foundation
import OpenSkyGameData
import simd

nonisolated public enum VelocityRamp: Sendable {
    /// What limits one step.
    public struct Limits: Equatable, Sendable {
        /// Units a second squared.
        public var acceleration: Float
        public var deceleration: Float
        /// Radians a second the direction of travel may turn.
        public var turnRate: Float

        public init(acceleration: Float, deceleration: Float, turnRate: Float) {
            self.acceleration = acceleration
            self.deceleration = deceleration
            self.turnRate = turnRate
        }

        /// The race's acceleration and deceleration times over the speed `reference`.
        public static func race(
            accelerationTime: Float, decelerationTime: Float, reference: Float, turnRate: Float
        ) -> Self {
            func rate(_ time: Float) -> Float {
                reference / MovementRamp.seconds(time)
            }
            return Self(
                acceleration: rate(accelerationTime), deceleration: rate(decelerationTime),
                turnRate: turnRate
            )
        }
    }

    /// The flat velocity after one frame of `deltaTime`.
    public static func step(
        velocity: SIMD2<Float>, wanted: SIMD2<Float>, limits: Limits, deltaTime: Float
    ) -> SIMD2<Float> {
        guard deltaTime > 0 else { return velocity }
        let speed = simd_length(velocity)
        let target = simd_length(wanted)
        if speed < 0.0001 {
            guard target > 0.0001 else { return .zero }
            return wanted / target * min(target, limits.acceleration * deltaTime)
        }
        let low = max(speed - limits.deceleration * deltaTime, 0)
        let high = speed + limits.acceleration * deltaTime
        let maximumTurn = limits.turnRate * deltaTime
        let reachable = { (fraction: Float) in
            isReachable(
                velocity + (wanted - velocity) * fraction, from: velocity,
                speed: (low: low, high: high), turn: maximumTurn
            )
        }
        // The set is not convex, so walk the line to its first exit, then narrow it down.
        let samples = 64
        var lower: Float = 0
        var upper: Float = 1
        for index in 1 ... samples {
            let fraction = Float(index) / Float(samples)
            guard reachable(fraction) else {
                upper = fraction
                break
            }
            lower = fraction
        }
        guard lower < 1 else { return wanted }
        for _ in 0 ..< 16 {
            let mid = (lower + upper) / 2
            if reachable(mid) {
                lower = mid
            } else {
                upper = mid
            }
        }
        return velocity + (wanted - velocity) * lower
    }

    private static func isReachable(
        _ point: SIMD2<Float>, from velocity: SIMD2<Float>, speed: (low: Float, high: Float),
        turn: Float
    ) -> Bool {
        let length = simd_length(point)
        guard length >= speed.low - 0.0001, length <= speed.high + 0.0001 else { return false }
        guard length > 0.0001 else { return true }
        let cosine = simd_dot(point, velocity) / (length * simd_length(velocity))
        return acos(min(max(cosine, -1), 1)) <= turn + 0.0001
    }
}
