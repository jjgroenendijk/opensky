// The triangle search of a fighter: the length of each step between two path points, and the
// ground it may not enter. See docs/skyrim/ai/combat-path-search.md.

import HeapModule
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

nonisolated struct NavigationCombatSearch {
    /// The share of the way from the edge to the centre of the triangle.
    static let centreShare: Float = 0.02
    /// What a step of the old path costs of its normal cost.
    static let oldPathShare: Float = 0.67
    static let oldPathTriangles = 1000
    /// The old path starts at its first piece that is nearer than this.
    static let oldPathReach: Float = 10

    struct Node {
        var cost: Float
        /// Kept from the first way into the triangle.
        let estimate: Float
        var point: SIMD3<Float>
        var previous: NavigationTriangleID?
        /// The queue entry that stands for the present way.
        var ticket: Int
    }

    /// Of two equal totals the newer one comes first.
    private struct Entry: Comparable {
        let total: Float
        let ticket: Int
        let node: NavigationTriangleID

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.total != rhs.total ? lhs.total < rhs.total : lhs.ticket > rhs.ticket
        }
    }

    let graph: RuntimeNavigationGraph
    let query: NavigationPathQuery
    let badEdges: Set<NavigationCrossing>
    /// Nil for a search without a goal.
    let target: SIMD3<Float>?
    /// What is left after a place, for a search without a goal.
    private let spotEstimate: NavigationSpotEstimate
    private let area: NavigationCombatRules.Area?
    private(set) var nodes: [NavigationTriangleID: Node] = [:]
    private var open = Heap<Entry>()
    private var tickets = 0
    private(set) var expanded = 0
    /// The triangle the search starts on.
    private(set) var root: NavigationTriangleID?

    init(
        _ query: NavigationPathQuery, graph: RuntimeNavigationGraph, target: SIMD3<Float>?,
        badEdges: Set<NavigationCrossing> = [], spotEstimate: NavigationSpotEstimate = .none
    ) {
        self.graph = graph
        self.query = query
        self.target = target
        self.spotEstimate = spotEstimate
        self.badEdges = badEdges
        area = query.combat.area.flatMap { $0.holds(query.start) ? $0 : nil }
    }

    /// A goal outside the area of a fighter that stands inside has no path.
    var mayReachTarget: Bool {
        guard let area, let target else { return true }
        return area.holds(target)
    }

    mutating func begin(at start: NavigationProjection) {
        root = start.triangle
        reach(start.triangle, at: start.position, cost: 0, from: nil)
    }

    /// The next triangle, the cheapest one that waits.
    mutating func next() -> NavigationTriangleID? {
        while let entry = open.popMin() {
            guard nodes[entry.node]?.ticket == entry.ticket else { continue }
            expanded += 1
            return entry.node
        }
        return nil
    }

    mutating func expand(_ id: NavigationTriangleID) {
        guard let node = nodes[id] else { return }
        for step in graph.edgeSteps(from: id, largeActor: query.largeActor)
            where step.target != node.previous && mayEnter(step.target, from: id)
        {
            guard
                let triangle = graph.triangle(step.target),
                let edge = graph.entryEdge(of: step, from: id)
            else { continue }
            let point = Self.pathPoint(into: triangle, across: edge, from: node.point)
            guard
                area?.holds(point) != false,
                let cost = stepCost(from: node.point, to: point)
            else { continue }
            reach(step.target, at: point, cost: node.cost + cost, from: id)
        }
    }

    private mutating func reach(
        _ id: NavigationTriangleID, at point: SIMD3<Float>, cost: Float,
        from previous: NavigationTriangleID?
    ) {
        if let known = nodes[id], known.cost <= cost { return }
        let estimate = nodes[id]?.estimate ?? target.map { simd_distance(point, $0) }
            ?? spotEstimate.value(at: point)
        tickets += 1
        nodes[id] = Node(
            cost: cost, estimate: estimate, point: point, previous: previous, ticket: tickets
        )
        open.insert(Entry(total: cost + estimate, ticket: tickets, node: id))
    }

    // MARK: - Steps

    private func mayEnter(_ id: NavigationTriangleID, from source: NavigationTriangleID) -> Bool {
        guard let triangle = graph.triangle(id) else { return false }
        if
            let limit = query.combat.searchLimit,
            simd_distance(triangle.centroid, query.start) > limit
        {
            return false
        }
        return !badEdges.contains(NavigationCrossing(source, id))
            && query.water.enters(water: triangle.flags.contains(.water))
            && graph.obstacleCost(entering: id, query: query) != nil
    }

    /// The point of the edge nearest to the last path point, moved a little inwards.
    static func pathPoint(
        into triangle: RuntimeNavigationTriangle, across edge: (SIMD3<Float>, SIMD3<Float>),
        from last: SIMD3<Float>
    ) -> SIMD3<Float> {
        let way = edge.1 - edge.0
        let square = simd_length_squared(way)
        let share = square > 0 ? simd_clamp(simd_dot(last - edge.0, way) / square, 0, 1) : 0
        return inwards(edge.0 + way * share, in: triangle)
    }

    private static func inwards(
        _ point: SIMD3<Float>, in triangle: RuntimeNavigationTriangle
    ) -> SIMD3<Float> {
        point + (triangle.centroid - point) * centreShare
    }

    /// Nil for a step that a closed zone refuses.
    func stepCost(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float? {
        var cost = simd_distance(start, end)
        for zone in query.avoidZones {
            guard let factor = zone.combatFactor(from: start, to: end) else { return nil }
            cost *= factor
        }
        return cost
    }

    // MARK: - The old path

    /// Puts the rest of the path under way into the search, in place of a start where the
    /// fighter stands. False when that path does not fit any more.
    mutating func beginOnOldPath() -> Bool {
        guard
            let rest = Self.rest(of: query.combat.oldPath, from: query.start),
            rest.allSatisfy({ graph.triangle(holding: $0) != nil }),
            var here = graph.triangle(holding: rest[0])
        else { return false }
        root = here
        var (last, cost) = (rest[0], Float(0))
        reach(here, at: last, cost: 0, from: nil)
        var count = 1
        for (from, to) in zip(rest, rest.dropFirst()) {
            guard let walk = graph.line(from: from, on: here, to: to) else { return true }
            for (id, crossing) in zip(walk.corridor.dropFirst(), walk.crossings) {
                guard count < Self.oldPathTriangles, let triangle = graph.triangle(id) else {
                    return true
                }
                let point = Self.inwards(crossing, in: triangle)
                let step = stepCost(from: last, to: point) ?? .greatestFiniteMagnitude
                cost += step * Self.oldPathShare
                reach(id, at: point, cost: cost, from: here)
                (here, last) = (id, point)
                count += 1
            }
        }
        return true
    }

    /// `path` from its point nearest to `place` on.
    static func rest(of path: [SIMD3<Float>], from place: SIMD3<Float>) -> [SIMD3<Float>]? {
        var least = Float.infinity
        var rest: [SIMD3<Float>]?
        for index in path.indices.dropLast() {
            let way = path[index + 1] - path[index]
            let square = simd_length_squared(way)
            let share = square > 0
                ? simd_clamp(simd_dot(place - path[index], way) / square, 0, 1) : 0
            let point = path[index] + way * share
            let distance = simd_distance(point, place)
            if distance < least {
                least = distance
                rest = [point] + path[(index + 1)...]
            }
            if distance < oldPathReach { break }
        }
        return rest
    }

    // MARK: - The result

    /// The triangles to `id` from the start, and the path point of each.
    func way(
        to id: NavigationTriangleID
    ) -> (triangles: [NavigationTriangleID], points: [SIMD3<Float>]) {
        var triangles: [NavigationTriangleID] = []
        var points: [SIMD3<Float>] = []
        var current: NavigationTriangleID? = id
        while let here = current, let node = nodes[here] {
            triangles.append(here)
            points.append(node.point)
            current = node.previous
        }
        return (triangles.reversed(), points.reversed())
    }
}

nonisolated extension RuntimeNavigationGraph.Pathfinder {
    /// The cheapest way of a fighter to the goal, or to the triangle nearest to it.
    static func combatCorridor(
        _ ends: NavigationProjectedEndpoints, _ goal: NavigationSearchGoal,
        graph: RuntimeNavigationGraph
    ) -> NavigationCorridor? {
        let target = ends.target
        var search = NavigationCombatSearch(
            goal.query, graph: graph, target: target.position, badEdges: goal.badEdges
        )
        guard search.mayReachTarget else { return nil }
        if goal.query.combat.oldPath.count < 2 || !search.beginOnOldPath() {
            search.begin(at: ends.start)
        }
        var nearest = NavigationNearest(
            search.root ?? ends.start.triangle, graph: graph, goal: target.position
        )
        while let node = search.next() {
            nearest.consider(node)
            if node == target.triangle {
                return corridor(to: ends, of: search)
            }
            search.expand(node)
        }
        return partialEndpoints(
            to: nearest.node, from: ends.start, query: goal.query, graph: graph
        ).map { corridor(to: $0, of: search) }
    }

    private static func corridor(
        to ends: NavigationProjectedEndpoints, of search: NavigationCombatSearch
    ) -> NavigationCorridor {
        let way = search.way(to: ends.target.triangle)
        var ends = ends
        if let first = way.triangles.first, let point = way.points.first {
            ends.start = NavigationProjection(
                triangle: first, position: point,
                distance: simd_distance(point, search.query.start)
            )
        }
        var corridor = NavigationCorridor(
            ends: ends, triangles: way.triangles, expanded: search.expanded
        )
        // The exact goal takes the place of the last path point.
        corridor.points = way.triangles.count > 1
            ? way.points.dropLast() + [ends.target.position]
            : way.points + [ends.target.position]
        return corridor
    }

    /// The first triangle by cost that `stops`, for a fighter without one goal.
    static func combatFlood(
        from start: NavigationProjection, query: NavigationPathQuery,
        graph: RuntimeNavigationGraph, spots: NavigationSpotSearch? = nil,
        where stops: (NavigationTriangleID, SIMD3<Float>) -> Bool
    ) -> NavigationTriangleID? {
        let estimate = spots?.estimate ?? .none
        var search = NavigationCombatSearch(
            query, graph: graph, target: nil, spotEstimate: estimate
        )
        search.begin(at: start)
        var nearest: (node: NavigationTriangleID, left: Float)?
        while let node = search.next() {
            if let centre = graph.triangle(node)?.centroid {
                if stops(node, centre) {
                    return node
                }
                let left = estimate.value(at: centre)
                if left < nearest?.left ?? .infinity {
                    nearest = (node, left)
                }
            }
            search.expand(node)
        }
        return spots?.takesNearest == true ? nearest?.node : nil
    }
}

nonisolated extension NavigationAvoidZone {
    /// What the zone multiplies the cost of a fighter's step by; nil when it refuses the step.
    /// Only the first point of the zone counts.
    func combatFactor(from first: SIMD3<Float>, to second: SIMD3<Float>) -> Float? {
        guard let part = NavigationZonePart(of: self, from: first, to: second) else { return 1 }
        guard !isClosed || part.leaves else { return nil }
        let cost = isClosed ? 1 : cost
        return (1 - part.share) + part.share * 2 * .pi * part.meanDistance / radius * cost
    }
}

/// The part of a step that lies inside a zone.
nonisolated struct NavigationZonePart {
    /// Of the step's length.
    let share: Float
    let meanDistance: Float
    /// The step starts inside and ends past its point nearest to the centre.
    let leaves: Bool

    /// Nil for a step that does not touch the zone.
    init?(of zone: NavigationAvoidZone, from first: SIMD3<Float>, to second: SIMD3<Float>) {
        let way = second - first
        let square = simd_length_squared(way)
        let offset = first - zone.start
        let outside = simd_length_squared(offset) - zone.radius * zone.radius
        guard zone.radius > 0 else { return nil }
        guard square > 0 else {
            guard outside < 0 else { return nil }
            (share, meanDistance, leaves) = (1, simd_length(offset), true)
            return
        }
        let nearest = -simd_dot(offset, way) / square
        let reach = nearest * nearest - outside / square
        guard reach > 0 else { return nil }
        let enter = max(nearest - reach.squareRoot(), 0)
        let exit = min(nearest + reach.squareRoot(), 1)
        guard exit > enter else { return nil }
        func distance(_ place: Float) -> Float {
            simd_length(offset + way * place)
        }
        let (start, end) = (distance(enter), distance(exit))
        let turn = (nearest - enter) / (exit - enter)
        if turn > 0, turn < 1 {
            let closest = distance(nearest)
            meanDistance = (start + closest) / 2 * turn + (closest + end) / 2 * (1 - turn)
        } else {
            meanDistance = (start + 2 * distance((enter + exit) / 2) + end) / 4
        }
        share = exit - enter
        leaves = outside < 0 && nearest < 1
    }
}

nonisolated extension RuntimeNavigationGraph {
    /// The edge, in a fighter's step, on which the path enters the next triangle. A ledge is
    /// entered on its lower edge, which leads back up.
    func entryEdge(
        of step: NavigationTransition, from source: NavigationTriangleID
    ) -> (SIMD3<Float>, SIMD3<Float>)? {
        if case let .edge(first, second) = step.portal { return (first, second) }
        guard
            let mesh = mesh(containing: step.target),
            let triangle = mesh.triangle(step.target.triangle)
        else { return nil }
        let links: [NavmeshGeometry.TriangleFlags] = [.edge01Link, .edge12Link, .edge20Link]
        let side = links.indices.first { side in
            let index = Int(triangle.neighbors[side])
            guard
                triangle.flags.contains(links[side]), mesh.edgeLinks.indices.contains(index)
            else { return false }
            let link = mesh.edgeLinks[index]
            return link.type == .ledgeUp && link.navmesh == source.navmesh
                && Int(link.triangle) == source.triangle
        }
        return side.map { Self.edge($0, of: triangle) }
    }
}
