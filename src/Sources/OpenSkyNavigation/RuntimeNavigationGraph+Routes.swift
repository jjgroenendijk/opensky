// The triangle search follows the route over whole navmeshes: pass 1 keeps to its loaded
// navmeshes, and a goal on a navmesh that is not loaded is reached in straight lines
// (docs/skyrim/ai/navigation.md#search).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// What one triangle search may enter, and the triangle it ends on.
nonisolated struct NavigationSearchGoal {
    let query: NavigationPathQuery
    /// The navmeshes a pass may enter; nil for every loaded one.
    var navmeshes: Set<FormID>?
    /// The edges the walker did not fit through in the passes before.
    var badEdges: Set<NavigationCrossing> = []
    private(set) var target = NavigationTriangleID(navmesh: FormID(stored: 0), triangle: 0)

    init(query: NavigationPathQuery, navmeshes: Set<FormID>? = nil) {
        self.query = query
        self.navmeshes = navmeshes
    }

    func with(target: NavigationTriangleID) -> Self {
        var goal = self
        goal.target = target
        return goal
    }
}

/// A route whose end lies on navmeshes that are not loaded.
nonisolated struct NavigationUnloadedRoute {
    let routes: NavmeshRouteMap
    /// The loaded navmeshes the route starts on.
    let loaded: [NavigationRouteStep]
    /// Where the triangle search ends: the point of the last loaded navmesh nearest the
    /// next one, or the door that leads to it.
    let exit: NavigationProjection
    let stretch: [NavigationRouteStep]

    /// `path` with straight lines through the rest of the route: each door and its far
    /// side, the centre of each navmesh, and the goal.
    func extend(_ path: NavigationPath, to goal: SIMD3<Float>) -> NavigationPath {
        var waypoints = path.waypoints
        var crossings = path.doorCrossings
        for (offset, step) in stretch.enumerated() {
            if
                let door = step.door, let near = routes.nearPoint(of: door),
                let far = routes.farSide(of: door)
            {
                waypoints.append(near)
                crossings.append(NavigationDoorCrossing(
                    door: door,
                    waypointIndex: waypoints.count - 1
                ))
                waypoints.append(far.position)
            }
            let isLast = offset == stretch.count - 1
            if let point = isLast ? goal : routes.nodes[step.navmesh]?.centre {
                waypoints.append(point)
            }
        }
        var extended = NavigationPath(
            waypoints: waypoints, doorCrossings: crossings, stats: path.stats,
            corridor: path.corridor, cellSequences: path.cellSequences, target: goal,
            ledgeCrossings: path.ledgeCrossings
        )
        extended.pendingNavmeshes = stretch.map(\.navmesh)
        extended.slopes = path.allSlopes() + Array(
            repeating: NavigationPathSlope(), count: waypoints.count - path.waypoints.count
        )
        return extended
    }
}

nonisolated extension RuntimeNavigationGraph {
    /// A route of this many loaded navmeshes or fewer also gets those round both ends.
    static let smallRouteCount = 3

    func isLoaded(_ navmesh: FormID) -> Bool {
        navmeshes[navmesh.rawValue] != nil
    }

    /// The route over whole navmeshes between two loaded ends. Nil without one, and then only
    /// pass 2 of the triangle search runs.
    func route(
        between ends: NavigationProjectedEndpoints, query: NavigationPathQuery
    ) -> [NavigationRouteStep]? {
        routes?.route(
            from: NavigationRouteEnd(
                navmesh: ends.start.triangle.navmesh, point: ends.start.position
            ),
            to: NavigationRouteEnd(
                navmesh: ends.target.triangle.navmesh, point: ends.target.position
            ),
            doorCost: query.routeDoorCost
        )
    }

    /// The navmeshes pass 1 may enter: the loaded ones of `steps`.
    func firstPassNavmeshes(
        of steps: [NavigationRouteStep], between ends: NavigationProjectedEndpoints
    ) -> Set<FormID> {
        var allowed = Set(steps.map(\.navmesh).filter(isLoaded))
        if let routes, allowed.count <= Self.smallRouteCount {
            for end in [ends.start.triangle.navmesh, ends.target.triangle.navmesh] {
                allowed.formUnion(loadedNavmeshes(round: end, routes: routes))
            }
        }
        return allowed
    }

    /// The loaded navmeshes of the cell that holds `navmesh`, and its loaded neighbours.
    private func loadedNavmeshes(round navmesh: FormID, routes: NavmeshRouteMap) -> [FormID] {
        let sameCell = navmeshes[navmesh.rawValue].flatMap { cellNavmeshes[$0.cell] } ?? []
        let node = routes.nodes[navmesh]
        let neighbours = (node?.edgeLinks ?? []) + (node?.preferredEdgeLinks ?? [])
        return sameCell.map { FormID(stored: $0) } + neighbours.filter(isLoaded)
    }

    private func goalNavmesh(
        from start: NavigationProjection, query: NavigationPathQuery, routes: NavmeshRouteMap
    ) -> FormID? {
        var space = query.targetSpace
        if
            space == nil, case let .exterior(world, _, _) = routes.nodes[start.triangle.navmesh]?
                .location
        {
            space = .world(world)
        }
        return space.flatMap {
            routes.navmesh(at: query.target, in: $0, loaded: loadedNavmesh(among:at:))
        }
    }

    /// The route to a goal whose navmesh is not loaded: in the start's worldspace, or in
    /// the query's target space.
    func unloadedRoute(
        from start: NavigationProjection, query: NavigationPathQuery
    ) -> NavigationUnloadedRoute? {
        guard
            let routes, let goal = goalNavmesh(from: start, query: query, routes: routes),
            let steps = routes.route(
                from: NavigationRouteEnd(navmesh: start.triangle.navmesh, point: start.position),
                to: NavigationRouteEnd(navmesh: goal, point: query.target),
                doorCost: query.routeDoorCost
            )
        else { return nil }
        let loadedCount = steps.prefix { isLoaded($0.navmesh) }.count
        guard loadedCount > 0, loadedCount < steps.count else { return nil }
        let next = steps[loadedCount]
        guard
            let toward = next.door.flatMap(routes.nearPoint(of:))
            ?? routes.nodes[next.navmesh]?.centre,
            let exit = nearestPoint(
                in: steps[loadedCount - 1].navmesh, to: toward, largeActor: query.largeActor
            )
        else { return nil }
        return NavigationUnloadedRoute(
            routes: routes, loaded: Array(steps[..<loadedCount]), exit: exit,
            stretch: Array(steps[loadedCount...])
        )
    }

    /// The point of a walkable triangle of `navmesh` nearest `point`.
    func nearestPoint(
        in navmesh: FormID, to point: SIMD3<Float>, largeActor: Bool
    ) -> NavigationProjection? {
        guard let mesh = navmeshes[navmesh.rawValue] else { return nil }
        var best: NavigationProjection?
        for (index, triangle) in mesh.triangles.enumerated()
            where triangle.isWalkable(largeActor: largeActor)
        {
            let closest = NavigationGeometry.closestPoint(on: triangle, to: point)
            let distance = simd_distance(closest, point)
            guard distance < best?.distance ?? .infinity else { continue }
            best = NavigationProjection(
                triangle: NavigationTriangleID(navmesh: navmesh, triangle: index),
                position: closest, distance: distance
            )
        }
        return best
    }
}

nonisolated extension NavigationPathQuery {
    /// What a load door adds to a route; nil for a door the walker may not use.
    func routeDoorCost(_ door: FormID) -> Float? {
        opensDoors && !doors.refused.contains(door) ? 0 : nil
    }
}
