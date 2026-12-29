// Fits a walkable line through a corridor of triangles, and searches the triangles again when
// the walker does not fit. See docs/skyrim/ai/path-fitting.md.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// An edge between two triangles, crossed either way.
nonisolated struct NavigationCrossing: Hashable, Sendable {
    let first: NavigationTriangleID
    let second: NavigationTriangleID

    init(_ one: NavigationTriangleID, _ other: NavigationTriangleID) {
        first = min(one, other)
        second = max(one, other)
    }
}

/// The triangles of a finished search, from start to goal.
nonisolated struct NavigationCorridor {
    let ends: NavigationProjectedEndpoints
    let triangles: [NavigationTriangleID]
    let expanded: Int
    /// The path points of a fighter's search, with the exact start and goal.
    var points: [SIMD3<Float>] = []
}

nonisolated struct NavigationFit {
    /// The angle and the radius from which an arc gets points at its ends.
    private static let wideAngle: Float = .pi / 9
    private static let wideRadius: Float = 50
    /// Any larger arc gets them.
    private static let longAngle: Float = .pi * 2 / 3
    private static let angleStep: Float = .pi / 3
    /// An edge narrower than the walker by this much is bad.
    private static let edgeClearance: Float = 2 * FitRules.clearance

    private(set) var points: [SIMD3<Float>] = []
    /// The direction of the path at the points where the fit knows it.
    private(set) var directions: [SIMD2<Float>?] = []
    private(set) var jumps: [Int] = []
    private(set) var isComplete = true
    /// The edges that the next search crosses at a higher cost; empty for a complete fit.
    private(set) var badEdges: Set<NavigationCrossing> = []

    private let walk: FitWalk

    init(
        _ corridor: NavigationCorridor,
        query: NavigationPathQuery,
        graph: RuntimeNavigationGraph
    ) {
        walk = FitWalk(graph: graph, query: query)
        let (start, goal) = (corridor.ends.start, corridor.ends.target)
        let split = FitSections(
            corridor.triangles, from: FitPlace(position: start.position, triangle: start.triangle),
            to: FitPlace(position: goal.position, triangle: goal.triangle), walk: walk
        )
        append(start.position)
        for (index, section) in split.sections.enumerated() {
            guard fit(section) else {
                isComplete = false
                badEdges = Set(split.crossed.filter { isBad($0.border) }.map(\.crossing))
                return
            }
            if split.jumps.contains(index) {
                jumps.append(points.count - 1)
            }
        }
    }

    private mutating func fit(_ section: FitSection) -> Bool {
        append(section.start.position)
        guard
            simd_distance(section.start.position, section.goal.position)
            > NavigationGeometry.epsilon
        else { return true }
        var walk = walk
        walk.isWater = section.isWater
        var search = FitSearch(section, walk: walk)
        let (bends, isComplete) = search.run()
        guard isComplete || bends.count > 1 else { return false }
        let first = points.count
        var last = section.start
        for (place, direction) in bends.dropFirst().flatMap({ Self.places(on: $0, walk: walk) }) {
            let crossings = walk.line(
                from: last, to: SIMD2(place.position.x, place.position.y)
            )?.walk.crossings ?? []
            let line = NavigationStraightLine.thinned(
                [last.position] + crossings + [place.position], height: walk.query.bodyHeight
            )
            let way = place.position - last.position
            let along = simd_length(SIMD2(way.x, way.y)) > 0
                ? simd_normalize(SIMD2(way.x, way.y)) : .zero
            line.dropFirst().dropLast().forEach { append($0, along) }
            append(place.position, direction)
            last = place
        }
        if section.isWater {
            lift(from: first, of: section)
        }
        return isComplete
    }

    private mutating func append(_ point: SIMD3<Float>, _ direction: SIMD2<Float>? = nil) {
        guard
            points.last.map({ simd_distance_squared($0, point) > NavigationGeometry.epsilon })
            ?? true
        else { return }
        points.append(point)
        directions.append(direction)
    }

    /// The points of the path on one circle, each with the direction of travel.
    private static func places(
        on bend: FitBend, walk: FitWalk
    ) -> [(place: FitPlace, direction: SIMD2<Float>?)] {
        guard bend.circle.radius > 0 else { return [(bend.arrival, nil)] }
        let hasEnds = bend.angle > wideAngle && bend.circle.radius > wideRadius
            || bend.angle > longAngle
        let steps = hasEnds ? Int(bend.angle / angleStep) + 1 : 2
        let angles = hasEnds
            ? (0 ... steps).map { bend.angle * Float($0) / Float(steps) } : [bend.angle / 2]
        return angles.map {
            let place = walk.arc($0, round: bend.circle, bend.turn, from: bend.arrival)
                ?? bend.arrival
            let out = (SIMD2(place.position.x, place.position.y) - bend.circle.flat)
                / bend.circle.radius
            return (place, SIMD2(-out.y, out.x) * bend.turn.rawValue)
        }
    }

    /// Points of a water section below the plane through its ends rise to it.
    private mutating func lift(from first: Int, of section: FitSection) {
        let (start, goal) = (section.start.position, section.goal.position)
        let way = SIMD2(goal.x - start.x, goal.y - start.y)
        let square = simd_length_squared(way)
        guard square > 0 else { return }
        for index in points.indices.dropFirst(first) {
            let share = simd_dot(SIMD2(points[index].x - start.x, points[index].y - start.y), way)
                / square
            points[index].z = max(points[index].z, start.z + (goal.z - start.z) * share)
        }
    }

    /// Too short for the walker, or both ends beside the same hard zone.
    private func isBad(_ border: NavigationBorder) -> Bool {
        let least = 2 * walk.query.capsuleRadius + Self.edgeClearance
        return simd_distance(border.first, border.second) < least
            || walk.query.avoidZones.contains { zone in
                zone.isHard && [border.first, border.second].allSatisfy {
                    simd_distance($0, zone.start) < zone.radius + least
                }
            }
    }
}

nonisolated extension RuntimeNavigationGraph.Pathfinder {
    private static let passes = 3

    /// Up to three passes of a triangle search and a fit.
    static func search(
        _ ends: NavigationProjectedEndpoints,
        _ goal: NavigationSearchGoal,
        graph: RuntimeNavigationGraph,
        scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult {
        var goal = goal
        var last: (corridor: NavigationCorridor, fit: NavigationFit)?
        for _ in 0 ..< passes {
            guard let corridor = corridor(ends, goal, graph: graph, scratch: &scratch) else {
                break
            }
            guard !goal.query.usesCombatSearch || !goal.query.combat.keepsPathPoints else {
                return rawPath(corridor, query: goal.query, graph: graph)
            }
            let fit = NavigationFit(corridor, query: goal.query, graph: graph)
            last = (corridor, fit)
            guard !fit.isComplete else { break }
            let known = goal.badEdges.count
            goal.badEdges.formUnion(fit.badEdges)
            // The same edges give the same corridor again.
            guard goal.badEdges.count > known else { break }
        }
        guard let last else { return .miss(.disconnected) }
        return path(last.corridor, last.fit, query: goal.query, graph: graph)
    }

    /// A walk over the points of the search, without a fit.
    private static func rawPath(
        _ corridor: NavigationCorridor, query: NavigationPathQuery, graph: RuntimeNavigationGraph
    ) -> NavigationPathResult {
        guard !corridor.ends.isIncomplete || query.allowsPartial else {
            return .miss(.disconnected)
        }
        var path = NavigationPath(
            waypoints: corridor.points, doorCrossings: [],
            stats: NavigationPathStats(
                nodesExpanded: corridor.expanded, corridorTriangleCount: corridor.triangles.count
            ),
            corridor: corridor.triangles,
            cellSequences: graph.cellSequences(of: corridor.triangles),
            target: corridor.ends.goal ?? query.target
        )
        path.isIncomplete = corridor.ends.isIncomplete
        return .path(path)
    }

    private static func path(
        _ corridor: NavigationCorridor, _ fit: NavigationFit, query: NavigationPathQuery,
        graph: RuntimeNavigationGraph
    ) -> NavigationPathResult {
        var ends = corridor.ends
        if !fit.isComplete {
            guard fit.points.count > 1, let end = fit.points.last else {
                return .miss(.disconnected)
            }
            switch NavigationPartialPath.use(
                end: end, goal: query.target, radius: query.goalRadius
            ) {
            case .goalMoves: ends.goal = end
            case .goalStays:
                ends.goal = query.target
                ends.isIncomplete = true
            case .unused: return .miss(.disconnected)
            }
        }
        guard !ends.isIncomplete || query.allowsPartial else { return .miss(.disconnected) }
        var path = NavigationPath(
            waypoints: fit.points,
            doorCrossings: [],
            stats: NavigationPathStats(
                nodesExpanded: corridor.expanded, corridorTriangleCount: corridor.triangles.count
            ),
            corridor: corridor.triangles,
            cellSequences: graph.cellSequences(of: corridor.triangles),
            target: ends.goal ?? query.target,
            ledgeCrossings: fit.jumps.map { NavigationLedgeCrossing(waypointIndex: $0) }
        )
        path.isIncomplete = ends.isIncomplete
        path.slopes = NavigationPathSmoothing.slopes(
            of: fit.points, known: fit.directions, query: query, graph: graph
        )
        return .path(path)
    }
}
