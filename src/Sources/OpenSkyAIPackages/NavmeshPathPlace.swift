// The nearest point a navmesh walker has found on its path. It only moves forward: the search
// goes on to the next leg while the best distance so far is 10 units or more. See
// docs/skyrim/ai/navigation.md#off-the-path.

import simd

nonisolated struct NavmeshPathPlace: Equatable, Sendable {
    /// Where the walker got the path, then its waypoints, so leg n ends at waypoint n.
    let points: [SIMD3<Float>]
    private(set) var leg = 0
    /// The nearest point's fraction along `leg`.
    private(set) var along: Float = 0
    /// The walker's distance from the nearest point.
    private(set) var distance: Float = 0

    /// From this distance on, the search goes on to the next leg.
    static let searchOnDistance: Float = 10

    init(start: SIMD3<Float>, waypoints: [SIMD3<Float>]) {
        points = [start] + waypoints
    }

    /// Moves the place to the point nearest to `feet`. Height counts only for a swimmer.
    mutating func follow(_ feet: SIMD3<Float>, countsHeight: Bool) {
        guard leg + 1 < points.count else { return }
        let axes = SIMD3<Float>(1, 1, countsHeight ? 1 : 0)
        var best = PathLegPoint(
            on: (points[leg] * axes, points[leg + 1] * axes), from: along, nearest: feet * axes
        )
        var next = leg + 1
        while best.distance >= Self.searchOnDistance, next + 1 < points.count {
            let candidate = PathLegPoint(
                on: (points[next] * axes, points[next + 1] * axes), from: 0, nearest: feet * axes
            )
            if candidate.distance <= best.distance {
                best = candidate
                leg = next
            }
            next += 1
        }
        along = best.along
        distance = best.distance
    }

    /// The length of the path from the nearest point to waypoint `end`; nil past it.
    func remaining(to end: Int) -> Float? {
        guard leg <= end, end + 1 < points.count else { return nil }
        let here = simd_mix(points[leg], points[leg + 1], SIMD3(repeating: along))
        return (leg ... end).reduce(-simd_distance(points[leg], here)) {
            $0 + simd_distance(points[$1], points[$1 + 1])
        }
    }
}

/// The point of one straight leg nearest to a walker.
nonisolated struct PathLegPoint: Equatable, Sendable {
    let point: SIMD3<Float>
    /// The fraction along the leg.
    let along: Float
    /// The walker's distance from `point`.
    let distance: Float

    /// Searches `leg` from the fraction `first` on.
    init(
        on leg: (start: SIMD3<Float>, end: SIMD3<Float>), from first: Float,
        nearest feet: SIMD3<Float>
    ) {
        let span = leg.end - leg.start
        let lengthSquared = simd_length_squared(span)
        along = lengthSquared > 0
            ? min(max(simd_dot(feet - leg.start, span) / lengthSquared, first), 1) : 1
        point = leg.start + span * along
        distance = simd_distance(point, feet)
    }
}
