// When a held flame launches, and the rays of one launch.
// See docs/skyrim/scripting/papyrus-destruction.md#held-flames.

public import simd

/// The rays one launch of a held flame casts, and when it launches.
nonisolated public enum HeldFlame {
    /// The angle between the ring and the aim when the flame's model gives none, in radians.
    public static let ringAngle: Float = 0.05
    /// The ring's share of the emitters' declination variation.
    static let ringShare: Float = 0.9
    static let ringRays = 3
    /// A flame that did not launch for longer is hidden.
    public static let shownAfterLaunch: Float = 0.3
    /// One turn around the aim, in radians.
    public static let fullTurn: Float = 2 * .pi

    public static func ringAngle(declinationVariation: Float) -> Float {
        ringShare * declinationVariation
    }

    /// Runs `timer` for one update. True when the flame launches: at once without a timer,
    /// then each time it reaches 0. What it went below 0 is lost.
    public static func launches(_ timer: inout Float?, by delta: Float, interval: Float) -> Bool {
        let left = timer.map { $0 - delta } ?? 0
        timer = left > 0 ? left : interval
        return left <= 0
    }

    /// The steepest pitch of an aim taken from a node, in radians.
    static let steepestPitch: Float = 89 * .pi / 180

    /// The heading and pitch of a node's Y axis, without its roll. Nil for a flattened node.
    public static func aim(ofNode node: float4x4) -> SIMD3<Float>? {
        let axis = SIMD3(node.columns.1.x, node.columns.1.y, node.columns.1.z)
        let length = simd_length(axis)
        guard length > 0 else { return nil }
        let pitch = simd_clamp(
            asin(simd_clamp(axis.z / length, -1, 1)),
            -steepestPitch,
            steepestPitch
        )
        let heading = atan2(axis.y, axis.x)
        return SIMD3(cos(pitch) * cos(heading), cos(pitch) * sin(heading), sin(pitch))
    }

    /// The middle line, and three rays evenly on a ring around it that starts at `turn` radians.
    public static func directions(
        along aim: SIMD3<Float>, turn: Float, angle ringAngle: Float = ringAngle
    ) -> [SIMD3<Float>] {
        let up = abs(aim.z) < 0.99 ? SIMD3<Float>(0, 0, 1) : SIMD3(1, 0, 0)
        let side = simd_normalize(simd_cross(aim, up))
        let above = simd_cross(side, aim)
        let ring = (0 ..< ringRays).map { index -> SIMD3<Float> in
            let angle = turn + Float(index) * fullTurn / Float(ringRays)
            let outward = side * cos(angle) + above * sin(angle)
            return aim * cos(ringAngle) + outward * sin(ringAngle)
        }
        return ring + [aim]
    }
}
