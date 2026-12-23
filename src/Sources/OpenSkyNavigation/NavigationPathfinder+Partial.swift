// A search that does not reach its goal keeps a path to the triangle nearest the goal,
// and uses it when it ends close enough (docs/skyrim/ai/navigation.md#search).

import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// The closed triangle with the smallest estimate to the goal; the first one on a tie.
nonisolated struct NavigationNearest {
    private let graph: RuntimeNavigationGraph
    private let goal: SIMD3<Float>
    private(set) var node: NavigationTriangleID
    private var distance: Float

    init(_ start: NavigationTriangleID, graph: RuntimeNavigationGraph, goal: SIMD3<Float>) {
        self.graph = graph
        self.goal = goal
        node = start
        distance = graph.triangle(start).map { simd_distance($0.centroid, goal) } ?? .infinity
    }

    mutating func consider(_ candidate: NavigationTriangleID) {
        guard
            let centre = graph.triangle(candidate)?.centroid,
            simd_distance(centre, goal) < distance
        else { return }
        node = candidate
        distance = simd_distance(centre, goal)
    }
}

nonisolated enum NavigationPartialPath {
    /// A partial path ends at most this far above or below the goal.
    static let heightReach: Float = 180
    /// Past the goal radius, a partial path may end this much further across.
    static let extraReach: Float = 256

    enum Use: Equatable {
        /// The goal moves to the path's end, so the walker arrives there.
        case goalMoves
        /// The goal stays, and the walker stops short of it.
        case goalStays
        case unused
    }

    static func use(end: SIMD3<Float>, goal: SIMD3<Float>, radius: Float) -> Use {
        guard abs(end.z - goal.z) < heightReach else { return .unused }
        let across = simd_distance(SIMD2(end.x, end.y), SIMD2(goal.x, goal.y))
        if across <= radius {
            return .goalMoves
        }
        return across <= radius + extraReach ? .goalStays : .unused
    }
}

nonisolated extension RuntimeNavigationGraph.Pathfinder {
    /// The endpoints of the partial path to `nearest`, or nil when it ends too far away.
    static func partialEndpoints(
        to nearest: NavigationTriangleID,
        from start: NavigationProjection,
        query: NavigationPathQuery,
        graph: RuntimeNavigationGraph
    ) -> NavigationProjectedEndpoints? {
        guard let triangle = graph.triangle(nearest) else { return nil }
        let goal = query.target
        let end = NavigationGeometry.closestPoint(on: triangle, to: goal)
        let use = NavigationPartialPath.use(end: end, goal: goal, radius: query.goalRadius)
        guard use != .unused else { return nil }
        var partial = NavigationProjectedEndpoints(
            start: start,
            target: NavigationProjection(
                triangle: nearest, position: end, distance: simd_distance(end, goal)
            )
        )
        partial.goal = use == .goalMoves ? end : goal
        partial.isIncomplete = use == .goalStays
        return partial
    }
}
