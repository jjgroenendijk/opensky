// The smoothed curve a static-pathing patrol walks through its markers, with no navmesh
// (docs/skyrim/ai/static-pathing-patrols.md#the-path).

import simd

nonisolated public enum StaticPathCurve {
    /// Spacing of the points the walker follows along the curve.
    public static let sampleSpacing: Float = 128

    /// The curve from `points[0]` through each later point. At an inner point the curve's
    /// direction is half the vector from the point before to the point after; an end
    /// point uses its one neighbour. The result leaves out the start and ends exactly on
    /// the last point.
    public static func samples(
        through points: [SIMD3<Float>], spacing: Float = sampleSpacing
    ) -> [SIMD3<Float>] {
        guard points.count > 1 else { return Array(points.dropFirst()) }
        let last = points.count - 1
        let tangents = points.indices.map { index -> SIMD3<Float> in
            switch index {
            case 0: points[1] - points[0]
            case last: points[last] - points[last - 1]
            default: (points[index + 1] - points[index - 1]) / 2
            }
        }
        var result: [SIMD3<Float>] = []
        for index in 0 ..< last {
            let (from, to) = (points[index], points[index + 1])
            let length = simd_distance(from, to)
            let steps = max(1, Int((length / max(spacing, 1)).rounded(.up)))
            for step in 1 ... steps {
                let time = Float(step) / Float(steps)
                result.append(step == steps ? to : hermite(
                    from: (from, tangents[index]), to: (to, tangents[index + 1]), at: time
                ))
            }
        }
        return result
    }

    private static func hermite(
        from start: (point: SIMD3<Float>, tangent: SIMD3<Float>),
        to end: (point: SIMD3<Float>, tangent: SIMD3<Float>),
        at time: Float
    ) -> SIMD3<Float> {
        let squared = time * time
        let cubed = squared * time
        return (2 * cubed - 3 * squared + 1) * start.point
            + (cubed - 2 * squared + time) * start.tangent
            + (-2 * cubed + 3 * squared) * end.point
            + (cubed - squared) * end.tangent
    }
}
