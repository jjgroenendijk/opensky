// When a Shout package's actor faces its target well enough to shout.
// See docs/skyrim/magic/shouts.md#an-npc-shout.

import simd

nonisolated public enum ShoutPackageAim {
    /// `fAIShoutToleranceDegrees`.
    public static let toleranceRadians: Float = 5 * .pi / 180
    /// `fAIShoutRetryDelaySeconds`: the wait after a shout that could not start.
    public static let retrySeconds: Float = 4
    /// How often a turning actor checks its facing again.
    public static let turnCheckSeconds: Float = 0.1
    /// The wait for the spell after the cast starts: the graph's fallback time.
    public static let castSeconds: Float = 1.5

    /// The cone around the shouter's body heading in which a nearer actor blocks.
    public static let blockRadians: Float = 10 * .pi / 180
    /// How long a blocked shout waits before it looks again.
    public static let blockedCheckSeconds: Float = 0.1

    /// Hold When Blocked: another actor nearer than the target, by 3D distance, whose
    /// yaw is within 10° of the shouter's body heading. The caller leaves out the shouter,
    /// the target, and disabled, dead, or downed actors.
    public static func isBlocked(
        shouter: (feet: SIMD3<Float>, yaw: Float), target: SIMD3<Float>,
        others: [SIMD3<Float>]
    ) -> Bool {
        let reach = simd_distance(shouter.feet, target)
        return others.contains { other in
            simd_distance(shouter.feet, other) < reach
                && facingError(yaw: shouter.yaw, from: shouter.feet, to: other) <= blockRadians
        }
    }

    /// Whether an actor at `origin` with `yaw` faces `point` within the tolerance.
    public static func faces(
        yaw: Float,
        from origin: SIMD3<Float>,
        to point: SIMD3<Float>
    ) -> Bool {
        facingError(yaw: yaw, from: origin, to: point) <= toleranceRadians
    }

    /// The turn, in radians from 0 to pi, between a yaw and the bearing to `point`.
    public static func facingError(
        yaw: Float,
        from origin: SIMD3<Float>,
        to point: SIMD3<Float>
    ) -> Float {
        let offset = SIMD2(point.x - origin.x, point.y - origin.y)
        guard simd_length(offset) > 0.001 else { return 0 }
        return abs(remainder(atan2(offset.y, offset.x) - yaw, 2 * .pi))
    }
}
