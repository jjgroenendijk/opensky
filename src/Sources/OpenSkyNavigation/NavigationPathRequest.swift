// One path request: both ends go onto the navmesh, the route over whole navmeshes plans the
// load doors, and each leg between them is a straight line or a triangle search. See
// docs/skyrim/ai/navigation-off-mesh.md.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

nonisolated struct NavigationPathRequest {
    /// A direct ground walk after a failure is tried below these distances.
    static let directReach: Float = 512
    static let combatDirectReach: Float = 1024
    /// And only by an actor smaller than this when the search failed.
    static let directRadius: Float = 80

    let query: NavigationPathQuery
    let graph: RuntimeNavigationGraph
    /// Nil when no physics world is there, and then no ground walk passes.
    let ground: NavigationGroundRay?

    /// Where the path meets the navmesh at its goal.
    private struct GoalEnd {
        var projection: NavigationProjection
        /// The goal beside the navmesh that a ground walk reaches from there.
        var tail: SIMD3<Float>?
        /// The path ends here in place of the goal.
        var movesGoal = false
        var isIncomplete = false
    }

    func run(scratch: inout NavigationQueryScratch) -> NavigationPathResult {
        guard graph.hasNavmesh(in: graph.homeCell(of: query.start)) else {
            return directWalk(within: Self.directReach, isAllowed: !query.isCombat)
                ?? .miss(.startProjection)
        }
        let landed = graph.landing(of: query.start)
        if
            landed == nil, query.isCombat,
            let walk = directWalk(within: Self.combatDirectReach)
        {
            return walk
        }
        guard let start = landed ?? joinedStart() else {
            return directWalk(within: Self.directReach, isAllowed: !query.isCombat)
                ?? .miss(.startProjection)
        }
        let result = query.flight?.headsForDoor == false
            ? flight(from: start, scratch: &scratch) : path(from: start, scratch: &scratch)
        guard case let .path(found) = result else { return result }
        return .path(landed == nil ? found.starting(at: query.start) : found)
    }

    /// The search of a run without a door names its own end.
    private func flight(
        from start: NavigationProjection, scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult {
        var flight = query
        flight.target = start.position
        flight.allowsPartial = false
        return RuntimeNavigationGraph.Pathfinder.search(
            NavigationProjectedEndpoints(start: start, target: start),
            NavigationSearchGoal(query: flight), graph: graph, scratch: &scratch
        )
    }

    private func path(
        from start: NavigationProjection, scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult {
        let goalCell = graph.homeCell(of: query.target)
        guard isInSpace(of: start), graph.installedCells[goalCell] != nil else {
            return pathToUnloadedGoal(from: start, scratch: &scratch) ?? .miss(.targetProjection)
        }
        guard graph.hasNavmesh(in: goalCell) else {
            return directWalk(within: Self.directReach, isAllowed: !query.isCombat)
                ?? .miss(.targetProjection)
        }
        if let target = graph.landing(of: query.target) {
            if isShortWalk(from: start, to: target), let walk = directWalk(within: .infinity) {
                return walk
            }
            return connected(
                NavigationProjectedEndpoints(start: start, target: target), scratch: &scratch
            )
        }
        let points = graph.edgePoints(
            round: query.target, connectedTo: query.isCombat ? start.triangle.navmesh : nil
        )
        if
            isShortWalk(from: start, to: points.first?.projection),
            let walk = directWalk(within: .infinity)
        {
            return walk
        }
        guard let end = goalEnd(among: points) else { return .miss(.targetProjection) }
        var ends = NavigationProjectedEndpoints(start: start, target: end.projection)
        ends.goal = end.movesGoal ? end.projection.position : query.target
        ends.isIncomplete = end.isIncomplete
        let result = connected(ends, scratch: &scratch)
        guard let tail = end.tail, case let .path(found) = result else { return result }
        return .path(found.ending(at: tail))
    }

    private func isInSpace(of start: NavigationProjection) -> Bool {
        guard let space = query.targetSpace else { return true }
        return space.holds(graph.routes?.nodes[start.triangle.navmesh]?.location)
    }

    // MARK: The ends

    private func joinedStart() -> NavigationProjection? {
        guard let ground else { return nil }
        return graph.edgePoints(round: query.start).first { point in
            NavigationGroundWalk.reaches(
                point.position, from: query.start, radius: query.capsuleRadius, ray: ground
            )
        }.map(graph.joined(at:))
    }

    private var goalReach: Float {
        query.goalRadius > 0 ? query.goalRadius : NavigationPathQuery.actorGoalRadius
    }

    private func isNearGoal(_ point: SIMD3<Float>) -> Bool {
        Self.flat(point, query.target) <= goalReach
            && NavigationEdgePoint.fits(query.target, edge: point)
    }

    private func goalEnd(among points: [NavigationEdgePoint]) -> GoalEnd? {
        guard let nearest = points.first else { return nil }
        if let near = points.first(where: { isNearGoal($0.position) }) {
            return GoalEnd(projection: near.projection, movesGoal: true)
        }
        if
            let ground,
            let last = points.first(where: { point in
                NavigationGroundWalk.reaches(
                    query.target, from: point.position, radius: query.capsuleRadius, ray: ground
                )
            })
        {
            return GoalEnd(projection: graph.joined(at: last), tail: query.target)
        }
        let isComplete = isNearGoal(nearest.edge)
        return GoalEnd(
            projection: nearest.projection, movesGoal: isComplete, isIncomplete: !isComplete
        )
    }

    // MARK: The direct walk

    private static func flat(_ first: SIMD3<Float>, _ second: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(first.x, first.y), SIMD2(second.x, second.y))
    }

    /// The path from start to goal over the ground, when no ray stops it.
    private func directWalk(within reach: Float, isAllowed: Bool = true) -> NavigationPathResult? {
        guard
            isAllowed, let ground, Self.flat(query.start, query.target) < reach,
            query.targetSpace == nil || graph.landing(of: query.start).map(isInSpace) != false,
            NavigationGroundWalk.reaches(
                query.target, from: query.start, radius: query.capsuleRadius, ray: ground
            )
        else { return nil }
        return .path(.through([query.start, query.target]))
    }

    /// The ends are nearer to each other than twice the way both have to the navmesh.
    private func isShortWalk(
        from start: NavigationProjection, to target: NavigationProjection?
    ) -> Bool {
        guard !query.isCombat, let target else { return false }
        let detour = [(start, query.start), (target, query.target)].reduce(Float(0)) { sum, end in
            graph.triangle(holding: end.1) == nil ? sum + end.0.distance : sum
        }
        return Self.flat(query.start, query.target) < 2 * detour
    }

    // MARK: The way between the ends

    /// The legs between the load doors of the route, or one leg without a door.
    private func connected(
        _ ends: NavigationProjectedEndpoints, scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult {
        // A fighter crosses no load door, and searches every loaded navmesh at once.
        guard !query.usesCombatSearch else {
            return leg(ends, steps: nil, query: query, scratch: &scratch)
        }
        let steps = graph.route(between: ends, query: query)
        if let steps, steps.contains(where: { $0.door != nil }) {
            return legs(steps, ends: ends, query: query, scratch: &scratch)
        }
        let result = leg(ends, steps: steps, query: query, scratch: &scratch)
        guard
            case .miss(.disconnected) = result, !query.isCombat,
            query.capsuleRadius < Self.directRadius,
            isLineBlocked(from: ends.start)
        else { return result }
        return directWalk(within: Self.directReach) ?? result
    }

    /// One line without a width decides whether the ground walk is tried.
    private func isLineBlocked(from start: NavigationProjection) -> Bool {
        graph.triangle(holding: query.start) == nil
            || graph.line(from: start.position, on: start.triangle, to: query.target) == nil
    }

    private func leg(
        _ ends: NavigationProjectedEndpoints, steps: [NavigationRouteStep]?,
        query: NavigationPathQuery, scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult {
        if let straight = graph.straightPath(between: ends, query: query) {
            return .path(straight)
        }
        // Pass 1 keeps to the loaded navmeshes of the route; pass 2 searches them all.
        if let steps {
            let firstPass = graph.firstPassNavmeshes(of: steps, between: ends)
            let result = RuntimeNavigationGraph.Pathfinder.search(
                ends, NavigationSearchGoal(query: query, navmeshes: firstPass),
                graph: graph, scratch: &scratch
            )
            if case .path = result {
                return result
            }
        }
        return RuntimeNavigationGraph.Pathfinder.search(
            ends, NavigationSearchGoal(query: query), graph: graph, scratch: &scratch
        )
    }

    /// Only the last leg may end in a partial path.
    private func legs(
        _ steps: [NavigationRouteStep], ends: NavigationProjectedEndpoints,
        query: NavigationPathQuery, scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult {
        var path: NavigationPath?
        var from = ends.start
        var first = 0
        for (index, step) in steps.enumerated() where index > 0 {
            guard let door = step.door else { continue }
            guard
                let near = graph.routes?.nearPoint(of: door),
                let far = graph.routes?.farSide(of: door)?.position,
                let exit = graph.nearestPoint(
                    in: steps[index - 1].navmesh, to: near, largeActor: query.largeActor
                ),
                let entry = graph.nearestPoint(
                    in: step.navmesh, to: far, largeActor: query.largeActor
                )
            else { return .miss(.disconnected) }
            var part = query
            part.target = exit.position
            part.goalRadius = -.infinity
            let result = leg(
                NavigationProjectedEndpoints(start: from, target: exit),
                steps: Array(steps[first ..< index]), query: part, scratch: &scratch
            )
            guard case let .path(found) = result else { return result }
            path = (path?.joined(to: found) ?? found).crossing(door, near: near, far: far)
            (from, first) = (entry, index)
        }
        var last = NavigationProjectedEndpoints(start: from, target: ends.target)
        last.goal = ends.goal
        last.isIncomplete = ends.isIncomplete
        let result = leg(last, steps: Array(steps[first...]), query: query, scratch: &scratch)
        guard case let .path(found) = result else { return result }
        return .path(path?.joined(to: found) ?? found)
    }

    /// The legs run to the end of the loaded stretch of the route, and straight lines go on
    /// from there.
    private func pathToUnloadedGoal(
        from start: NavigationProjection, scratch: inout NavigationQueryScratch
    ) -> NavigationPathResult? {
        guard let route = graph.unloadedRoute(from: start, query: query) else { return nil }
        var part = query
        part.target = route.exit.position
        part.goalRadius = -.infinity
        let result = legs(
            route.loaded, ends: NavigationProjectedEndpoints(start: start, target: route.exit),
            query: part, scratch: &scratch
        )
        guard case let .path(path) = result else { return result }
        return .path(route.extend(path, to: query.target))
    }
}

nonisolated extension NavigationPath {
    private func rebuilt(
        _ points: [SIMD3<Float>], shift: Int = 0, target: SIMD3<Float>? = nil,
        doors: [NavigationDoorCrossing] = [], ledges: [NavigationLedgeCrossing] = [],
        slopes: [NavigationPathSlope]
    ) -> NavigationPath {
        var path = NavigationPath(
            waypoints: points,
            doorCrossings: doorCrossings.map {
                NavigationDoorCrossing(door: $0.door, waypointIndex: $0.waypointIndex + shift)
            } + doors,
            stats: stats, corridor: corridor, cellSequences: cellSequences,
            target: target ?? self.target,
            ledgeCrossings: ledgeCrossings.map {
                NavigationLedgeCrossing(waypointIndex: $0.waypointIndex + shift)
            } + ledges
        )
        path.pendingNavmeshes = pendingNavmeshes
        path.isIncomplete = isIncomplete
        path.slopes = slopes
        return path
    }

    /// The slopes, with those of the stretches in `straight` set to zero.
    func allSlopes(straight: Range<Int> = 0 ..< 0) -> [NavigationPathSlope] {
        let count = max(waypoints.count - 1, 0)
        let known = slopes.count == count
        return (0 ..< count).map {
            known && !straight.contains($0) ? slopes[$0] : NavigationPathSlope()
        }
    }

    /// The walk over the ground to the first point of the path.
    func starting(at point: SIMD3<Float>) -> NavigationPath {
        guard waypoints.first != point else { return self }
        // No triangle holds the new point, so the whole leg up to a door is straight.
        let leg = doorCrossings.first?.waypointIndex ?? waypoints.count
        return rebuilt(
            [point] + waypoints, shift: 1,
            slopes: [NavigationPathSlope()] + allSlopes(straight: 0 ..< leg)
        )
    }

    /// The walk over the ground from the last point of the path. A partial path stops short
    /// of the edge, so nothing follows it.
    func ending(at point: SIMD3<Float>) -> NavigationPath {
        guard !isIncomplete else { return self }
        let leg = doorCrossings.last.map { $0.waypointIndex + 1 } ?? 0
        return rebuilt(
            waypoints + [point], target: point,
            slopes: allSlopes(straight: leg ..< max(waypoints.count, leg)) + [NavigationPathSlope()]
        )
    }

    /// The path goes on through a load door, from its `near` side to its `far` side.
    func crossing(_ door: FormID, near: SIMD3<Float>, far: SIMD3<Float>) -> NavigationPath {
        let points = waypoints.last == near ? waypoints : waypoints + [near]
        return rebuilt(
            points + [far],
            doors: [NavigationDoorCrossing(door: door, waypointIndex: points.count - 1)],
            slopes: allSlopes() + Array(
                repeating: NavigationPathSlope(), count: points.count + 1 - waypoints.count
            )
        )
    }

    /// This path, then `next`, which starts where this one ends.
    func joined(to next: NavigationPath) -> NavigationPath {
        let more = next.waypoints.first == waypoints.last
            ? Array(next.waypoints.dropFirst()) : next.waypoints
        let shift = waypoints.count + more.count - next.waypoints.count
        let path = rebuilt(
            waypoints + more,
            doors: next.doorCrossings.map {
                NavigationDoorCrossing(door: $0.door, waypointIndex: $0.waypointIndex + shift)
            },
            ledges: next.ledgeCrossings.map {
                NavigationLedgeCrossing(waypointIndex: $0.waypointIndex + shift)
            },
            slopes: allSlopes()
                + (more.count == next.waypoints.count ? [NavigationPathSlope()] : [])
                + next.allSlopes()
        )
        var whole = NavigationPath(
            waypoints: path.waypoints, doorCrossings: path.doorCrossings,
            stats: NavigationPathStats(
                nodesExpanded: stats.nodesExpanded + next.stats.nodesExpanded,
                corridorTriangleCount: corridor.count + next.corridor.count
            ),
            corridor: corridor + next.corridor,
            cellSequences: cellSequences.merging(next.cellSequences) { first, _ in first },
            target: next.target, ledgeCrossings: path.ledgeCrossings
        )
        whole.isIncomplete = next.isIncomplete
        whole.slopes = path.slopes
        return whole
    }
}
