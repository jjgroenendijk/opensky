// The tangents of the curve through the points of a fitted path, short enough to stay on the
// navmesh. See docs/skyrim/ai/following-a-path.md#the-curve.

import OpenSkyWorldInterface
import simd

nonisolated struct NavigationPathSmoothing {
    /// A start heading or a goal facing counts only this far from the next point.
    private static let headingReach: Float = 64
    /// Two neighbours nearer than this give no direction.
    private static let leastSpan: Float = 0.1
    /// The shares of a length that are tried when the line between two handles is blocked.
    private static let tries: [Float] = [1, 0.5, 0.25]
    private static let leastProgress: Float = 0.01

    private let points: [SIMD3<Float>]
    private let graph: RuntimeNavigationGraph
    private let triangles: [NavigationTriangleID]
    private var directions: [SIMD2<Float>]
    private var lengths: [Float?]

    /// The slopes of the stretches between `points`; empty when a point has no triangle.
    /// `known` holds the directions that the fit gave some points.
    static func slopes(
        of points: [SIMD3<Float>], known: [SIMD2<Float>?] = [], query: NavigationPathQuery,
        graph: RuntimeNavigationGraph
    ) -> [NavigationPathSlope] {
        guard
            var smoothing = NavigationPathSmoothing(
                points,
                known: known,
                query: query,
                graph: graph
            )
        else { return [] }
        return smoothing.run()
    }

    private init?(
        _ points: [SIMD3<Float>], known: [SIMD2<Float>?], query: NavigationPathQuery,
        graph: RuntimeNavigationGraph
    ) {
        let triangles = points.compactMap { graph.triangle(holding: $0) }
        guard points.count > 1, triangles.count == points.count else { return nil }
        self.points = points
        self.graph = graph
        self.triangles = triangles
        let last = points.count - 1
        directions = points.indices.map { index in
            if known.indices.contains(index), let direction = known[index] {
                return direction
            }
            return Self.unit(from: points[max(index - 1, 0)], to: points[min(index + 1, last)])
        }
        if
            Self.flat(points[0], points[1]) > Self.headingReach,
            let heading = NavigationStartHeading(query, second: points[1], graph: graph).heading
        {
            directions[0] = heading
        }
        if
            Self.flat(points[last - 1], points[last]) > Self.headingReach,
            let facing = query.goalFacing
        {
            directions[last] = facing
        }
        lengths = directions.map { $0 == .zero ? 0 : nil }
    }

    private mutating func run() -> [NavigationPathSlope] {
        let order = points.indices.dropLast().sorted {
            Self.flat(points[$0], points[$0 + 1]) < Self.flat(points[$1], points[$1 + 1])
        }
        for stretch in order {
            fit(stretch)
        }
        let tangents = points.indices.map { SIMD3(directions[$0] * (lengths[$0] ?? 0), 0) }
        return zip(tangents, tangents.dropFirst()).map { NavigationPathSlope(start: $0, end: $1) }
    }

    /// Sets the lengths at both ends of the stretch from `first` on.
    private mutating func fit(_ first: Int) {
        let second = first + 1
        let way = SIMD2(points[second].x - points[first].x, points[second].y - points[first].y)
        let progress = (
            simd_dot(way, directions[first]), simd_dot(way, directions[second])
        )
        var isNew = (lengths[first] == nil, lengths[second] == nil)
        var (start, end): (Float, Float) = switch (lengths[first], lengths[second]) {
        case let (known?, nil):
            (known, Self.other(than: known, progress: progress, square: simd_length_squared(way)))
        case let (nil, known?):
            (
                Self.other(
                    than: known, progress: (progress.1, progress.0),
                    square: simd_length_squared(way)
                ), known
            )
        case let (one?, other?): (one, other)
        case (nil, nil): (.infinity, .infinity)
        }
        let done = (progress.0 * start + progress.1 * end) / 3
        if !done.isFinite || done > simd_length_squared(way) * (1 + NavigationGeometry.epsilon) {
            start = simd_clamp(3 * progress.0, 0, simd_length(way))
            end = simd_clamp(3 * progress.1, 0, simd_length(way))
            isNew = (true, true)
        }
        if isNew.0 || isNew.1 {
            shorten(&start, &end, isNew: isNew, stretch: first)
        }
        lengths[first] = start
        lengths[second] = end
    }

    /// The length at the free end of a stretch whose other end has the length `known`.
    private static func other(
        than known: Float, progress: (known: Float, free: Float), square: Float
    ) -> Float {
        let left = square - progress.known * known / 3
        guard progress.free > leastProgress, left > 0 else {
            return min(known, max(0, 3 * progress.free))
        }
        return min(known, 3 * left / progress.free)
    }

    /// Shortens the new lengths until the handles of the curve lie on the navmesh.
    private func shorten(
        _ start: inout Float, _ end: inout Float, isNew: (start: Bool, end: Bool), stretch: Int
    ) {
        let (first, second) = (stretch, stretch + 1)
        if isNew.start {
            start = reach(from: first, along: directions[first], length: start)
        }
        if isNew.end {
            end = reach(from: second, along: -directions[second], length: end)
        }
        for share in Self.tries {
            let from = isNew.start ? start * share : 0
            let to = isNew.end ? end * share : 0
            guard isClear(from: (first, from), to: (second, to)) else { continue }
            start = isNew.start ? from : start
            end = isNew.end ? to : end
            return
        }
        start = isNew.start ? 0 : start
        end = isNew.end ? 0 : end
    }

    /// `length`, or 3 times the way to what stops the line to the handle.
    private func reach(from index: Int, along direction: SIMD2<Float>, length: Float) -> Float {
        let handle = points[index] + SIMD3(direction * (length / 3), 0)
        let walked = graph.walk(from: points[index], on: triangles[index], to: handle)
        return walked.isClear ? length : min(length, 3 * Self.flat(points[index], walked.end))
    }

    private func isClear(
        from start: (index: Int, length: Float), to end: (index: Int, length: Float)
    ) -> Bool {
        let first = points[start.index] + SIMD3(directions[start.index] * (start.length / 3), 0)
        let second = points[end.index] - SIMD3(directions[end.index] * (end.length / 3), 0)
        let handle = graph.walk(from: points[start.index], on: triangles[start.index], to: first)
        guard handle.isClear else { return false }
        return graph.walk(from: handle.end, on: handle.node, to: second).isClear
    }

    static func flat(_ first: SIMD3<Float>, _ second: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(first.x, first.y), SIMD2(second.x, second.y))
    }

    private static func unit(from first: SIMD3<Float>, to second: SIMD3<Float>) -> SIMD2<Float> {
        let length = flat(first, second)
        guard length >= leastSpan else { return .zero }
        return SIMD2(second.x - first.x, second.y - first.y) / length
    }
}

/// The heading a request starts with, unless it must be dropped
/// (docs/skyrim/ai/following-a-path.md#the-directions).
nonisolated private struct NavigationStartHeading {
    /// The cosine of about 134°.
    private static let leastCosine: Float = -0.695
    private static let checkReach: Float = 256

    let heading: SIMD2<Float>?

    init(_ query: NavigationPathQuery, second: SIMD3<Float>, graph: RuntimeNavigationGraph) {
        guard let wanted = query.startHeading else {
            heading = nil
            return
        }
        let start = SIMD2(query.start.x, query.start.y)
        let goal = SIMD2(query.target.x, query.target.y)
        let side = SIMD2(-wanted.y, wanted.x) * query.turningRadius
        let isTooNear = [start + side, start - side].contains {
            simd_distance($0, goal) < query.turningRadius
        }
        let way = SIMD2(second.x, second.y) - start
        let isBack = simd_dot(way, wanted) < Self.leastCosine * simd_length(way)
        heading = !isTooNear && !isBack
            && Self.leadsBack(query, along: wanted, to: second, graph: graph) ? wanted : nil
    }

    /// The way from a point well ahead back to the second point is clear for the walker.
    private static func leadsBack(
        _ query: NavigationPathQuery, along heading: SIMD2<Float>, to second: SIMD3<Float>,
        graph: RuntimeNavigationGraph
    ) -> Bool {
        let walk = FitWalk(graph: graph, query: query)
        let start = SIMD2(query.start.x, query.start.y)
        let goal = SIMD2(second.x, second.y)
        guard
            let node = graph.triangle(holding: query.start),
            let ahead = walk.line(
                from: FitPlace(position: query.start, triangle: node),
                to: start + heading * checkReach
            )
        else { return false }
        return walk.line(from: ahead.place, to: goal) != nil
            && walk.sidesAreFree(from: ahead.place, to: goal, pulled: (false, true), skipped: nil)
    }
}
