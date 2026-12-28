// One stretch of the curve through a path's points
// (docs/skyrim/ai/following-a-path.md#the-curve).

import simd

nonisolated extension SIMD2<Float> {
    /// The unit vector of a compass heading in radians, clockwise from north.
    public init(heading: Float) {
        self.init(sinf(heading), cosf(heading))
    }
}

nonisolated public struct PathCubic: Equatable, Sendable {
    /// A slope shorter than this has no direction.
    public static let leastSlope: Float = 1e-3

    public var start: SIMD3<Float>
    public var startTangent: SIMD3<Float>
    public var end: SIMD3<Float>
    public var endTangent: SIMD3<Float>
    /// The height lies on the straight slope from start to end, not on the cubic.
    public var hasStraightSlope: Bool

    public init(
        from start: (point: SIMD3<Float>, tangent: SIMD3<Float>),
        to end: (point: SIMD3<Float>, tangent: SIMD3<Float>),
        hasStraightSlope: Bool = false
    ) {
        self.start = start.point
        startTangent = start.tangent
        self.end = end.point
        endTangent = end.tangent
        self.hasStraightSlope = hasStraightSlope
    }

    public func point(at time: Float) -> SIMD3<Float> {
        let squared = time * time
        let cubed = squared * time
        var point = (2 * cubed - 3 * squared + 1) * start
            + (cubed - 2 * squared + time) * startTangent
            + (3 * squared - 2 * cubed) * end
            + (cubed - squared) * endTangent
        if hasStraightSlope {
            let way = SIMD2(end.x - start.x, end.y - start.y)
            let square = simd_length_squared(way)
            let done = simd_dot(SIMD2(point.x - start.x, point.y - start.y), way)
            let share = square > 0 ? simd_clamp(done / square, 0, 1) : time
            point.z = start.z + (end.z - start.z) * share
        }
        return point
    }

    /// The change of the point per unit of time.
    public func slope(at time: Float) -> SIMD3<Float> {
        let squared = time * time
        return 6 * (squared - time) * (start - end)
            + (3 * squared - 4 * time + 1) * startTangent
            + (3 * squared - 2 * time) * endTangent
    }

    /// The radius of the bend, seen from above; infinite on a straight part.
    public func bendRadius(at time: Float) -> Float {
        let slope = slope(at: time)
        let change = (12 * time - 6) * (start - end)
            + (6 * time - 4) * startTangent + (6 * time - 2) * endTangent
        let length = simd_length(SIMD2(slope.x, slope.y))
        let turn = abs(slope.x * change.y - slope.y * change.x)
        guard length > Self.leastSlope, turn > 0 else { return .infinity }
        return length * length * length / turn
    }
}
