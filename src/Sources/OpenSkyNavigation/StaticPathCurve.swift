// The smoothed curve a static-pathing patrol walks through its markers, with no navmesh
// (docs/skyrim/ai/static-pathing-patrols.md#the-path).

public import OpenSkyWorldInterface
import simd

nonisolated public enum StaticPathCurve {
    /// The largest space between two points of the path.
    public static let sampleSpacing: Float = 128

    /// The curve from `points[0]` through each later point. At an inner point the curve's
    /// direction is half the vector from the point before to the point after; an end
    /// point uses its one neighbour. The path has points between them, with the slopes
    /// that keep it on the same curve, and ends exactly on the last point.
    public static func path(
        through points: [SIMD3<Float>], spacing: Float = sampleSpacing
    ) -> NavigationPath {
        guard let first = points.first, points.count > 1 else { return .through(points) }
        let last = points.count - 1
        let tangents = points.indices.map { index -> SIMD3<Float> in
            switch index {
            case 0: points[1] - points[0]
            case last: points[last] - points[last - 1]
            default: (points[index + 1] - points[index - 1]) / 2
            }
        }
        var waypoints = [first]
        // Each part keeps its own slopes, because the parts of two stretches differ in size.
        var slopes: [NavigationPathSlope] = []
        for index in 0 ..< last {
            let cubic = PathCubic(
                from: (points[index], tangents[index]), to: (points[index + 1], tangents[index + 1])
            )
            let length = simd_distance(cubic.start, cubic.end)
            let steps = max(1, Int((length / max(spacing, 1)).rounded(.up)))
            for step in 1 ... steps {
                let times = (Float(step - 1) / Float(steps), Float(step) / Float(steps))
                waypoints.append(step == steps ? points[index + 1] : cubic.point(at: times.1))
                slopes.append(NavigationPathSlope(
                    start: cubic.slope(at: times.0) / Float(steps),
                    end: cubic.slope(at: times.1) / Float(steps)
                ))
            }
        }
        var path = NavigationPath.through(waypoints)
        path.slopes = slopes
        return path
    }
}
