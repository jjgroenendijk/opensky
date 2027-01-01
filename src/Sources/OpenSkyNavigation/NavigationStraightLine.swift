// The straight line a request tries before the triangle search: three lines walked from
// triangle to triangle. See docs/skyrim/ai/navigation-off-mesh.md#the-straight-line-check.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

/// A line walked over the navmesh.
nonisolated struct NavigationLineWalk {
    /// The triangles in the order the line meets them.
    let corridor: [NavigationTriangleID]
    /// Where the line crosses each border, at navmesh height.
    let crossings: [SIMD3<Float>]
}

/// How far a line got over the navmesh.
nonisolated struct NavigationReach {
    let end: SIMD3<Float>
    let node: NavigationTriangleID
    /// It got to the point it was meant for.
    let isClear: Bool
}

nonisolated enum NavigationStraightLine {
    /// A line fails when it would enter one more triangle than this.
    static let triangleLimit = 1000
    /// The share of the path radius between the middle line and a side line.
    static let sideShare: Float = 0.9
    /// A side line is this share of the path radius shorter at each end.
    static let pullShare: Float = 0.45
    /// An actor of this path radius keeps its lines off "no large creatures" triangles.
    static let largeRadius: Float = 80
    /// The path gets a point where the ground is this share of the actor's height off the line.
    static let heightShare: Float = 0.25

    /// The lines to the left and right of the one from `start` to `end`, `offset` away and
    /// `pull` shorter at each end, or 0.45 of the length where that is less. A line of no
    /// length has none.
    static func sides(
        from start: SIMD3<Float>, to end: SIMD3<Float>, offset: Float, pull: Float
    ) -> [(start: SIMD3<Float>, end: SIMD3<Float>)] {
        let along = SIMD2(end.x - start.x, end.y - start.y)
        let length = simd_length(along)
        guard length > NavigationGeometry.epsilon, offset > 0 else { return [] }
        let inward = along / length * min(pull, pullShare * length)
        let across = SIMD2(-along.y, along.x) / length * offset
        return [across, -across].map { side in
            (start + SIMD3(side + inward, 0), end + SIMD3(side - inward, 0))
        }
    }

    /// `points` without those the straight parts between the others pass close to.
    static func thinned(_ points: [SIMD3<Float>], height: Float) -> [SIMD3<Float>] {
        guard let first = points.first, let last = points.last, points.count > 1 else {
            return points
        }
        var kept = [first]
        var anchor = 0
        for end in points.indices.dropFirst(2) {
            let line = NavigationOpenEdge(
                first: 0, last: 0, start: points[anchor], end: points[end]
            )
            let isOff = points[anchor + 1 ..< end].contains {
                line.distance(to: $0) >= heightShare * height
            }
            if isOff {
                anchor = end - 1
                kept.append(points[anchor])
            }
        }
        return kept + [last]
    }
}

/// What a walk on a straight line may cross.
nonisolated struct NavigationLineRules: OptionSet {
    let rawValue: Int

    /// A ledge does not stop it.
    static let passesLinks = Self(rawValue: 1 << 0)
    /// Water and a triangle under an opening door or an obstacle stop it.
    static let keepsToOpenGround = Self(rawValue: 1 << 1)
}

/// One border a line crosses.
nonisolated struct NavigationLineStep {
    let from: RuntimeNavigationTriangle
    let node: NavigationTriangleID
    let into: RuntimeNavigationTriangle
    /// The border is a link to another navmesh that is not a plain portal.
    let isSpecialLink: Bool

    /// One of the two triangles is water.
    var touchesWater: Bool {
        from.flags.contains(.water) || into.flags.contains(.water)
    }
}

nonisolated extension RuntimeNavigationGraph {
    /// The walk from `start` on `node` to `end`; nil when the line meets an edge with no
    /// neighbour, a ledge up, a navmesh that is not loaded, or a border `crosses` refuses.
    func line(
        from start: SIMD3<Float>, on node: NavigationTriangleID, to end: SIMD3<Float>,
        crosses: (NavigationLineStep) -> Bool = { _ in true }
    ) -> NavigationLineWalk? {
        let origin = SIMD2(start.x, start.y)
        let goal = SIMD2(end.x, end.y)
        var corridor = [node]
        var crossings: [SIMD3<Float>] = []
        while corridor.count <= NavigationStraightLine.triangleLimit {
            let here = corridor[corridor.count - 1]
            guard let triangle = triangle(here) else { return nil }
            if triangle.vertices.holds(goal) {
                return NavigationLineWalk(corridor: corridor, crossings: crossings)
            }
            guard
                let exit = triangle.vertices.exit(from: origin, toward: goal - origin),
                let step = step(from: here, across: exit.side), crosses(step)
            else { return nil }
            corridor.append(step.node)
            crossings.append(exit.point)
        }
        return nil
    }

    /// Walks straight from `start` toward `end`: the point at navmesh height where the walk
    /// stops, and whether that is the end. Nil when no navmesh is under `start`.
    public func clearLine(
        from start: SIMD3<Float>, to end: SIMD3<Float>
    ) -> (end: SIMD3<Float>, isClear: Bool)? {
        triangle(holding: start).map { node in
            let walked = walk(from: start, on: node, to: end, rules: .passesLinks)
            return (walked.end, walked.isClear)
        }
    }

    /// The walk from `start` on `node`, which goes as far as the navmesh does and
    /// `rules` let it.
    func walk(
        from start: SIMD3<Float>, on node: NavigationTriangleID, to end: SIMD3<Float>,
        rules: NavigationLineRules = []
    ) -> NavigationReach {
        var here = node
        let origin = SIMD2(start.x, start.y)
        let goal = SIMD2(end.x, end.y)
        var reached = start
        for _ in 0 ... NavigationStraightLine.triangleLimit {
            guard let triangle = triangle(here) else { break }
            if triangle.vertices.holds(goal) {
                return NavigationReach(
                    end: NavigationGeometry.closestPoint(on: triangle, to: end), node: here,
                    isClear: true
                )
            }
            guard let exit = triangle.vertices.exit(from: origin, toward: goal - origin) else {
                break
            }
            reached = exit.point
            guard
                let step = step(from: here, across: exit.side),
                rules.contains(.passesLinks) || !step.isSpecialLink,
                !rules.contains(.keepsToOpenGround) || isOpenGround(step)
            else { break }
            here = step.node
        }
        return NavigationReach(end: reached, node: here, isClear: false)
    }

    private func isOpenGround(_ step: NavigationLineStep) -> Bool {
        !step.into.flags.contains(.water) && obstacles.blocked[step.node]?.isEmpty != false
            && obstacles.byTriangle[step.node]?.isEmpty != false
    }

    /// Whether a line may cross that side of the triangle.
    func hasStep(from node: NavigationTriangleID, across side: Int) -> Bool {
        step(from: node, across: side) != nil
    }

    /// The step across a side, unless no line may cross there.
    private func step(from node: NavigationTriangleID, across side: Int) -> NavigationLineStep? {
        guard let mesh = mesh(containing: node), let triangle = mesh.triangle(node.triangle) else {
            return nil
        }
        let links: [NavmeshGeometry.TriangleFlags] = [.edge01Link, .edge12Link, .edge20Link]
        let index = Int(triangle.neighbors[side])
        guard index >= 0 else { return nil }
        var next = NavigationTriangleID(navmesh: node.navmesh, triangle: index)
        var isSpecial = false
        if triangle.flags.contains(links[side]) {
            guard mesh.edgeLinks.indices.contains(index) else { return nil }
            let link = mesh.edgeLinks[index]
            guard link.triangle >= 0, link.type != .ledgeUp else { return nil }
            next = NavigationTriangleID(navmesh: link.navmesh, triangle: Int(link.triangle))
            isSpecial = link.type != .portal
        }
        guard let into = self.triangle(next), !into.isDegenerate else { return nil }
        return NavigationLineStep(from: triangle, node: next, into: into, isSpecialLink: isSpecial)
    }

    /// The straight path between two ends, when a line in the middle and one on each side of
    /// the walker all pass.
    func straightPath(
        between ends: NavigationProjectedEndpoints, query: NavigationPathQuery
    ) -> NavigationPath? {
        let start = ends.start.position
        let goal = ends.target.position
        let middle = query.isCombat
            ? combatLine(between: ends, query: query) : plainLine(between: ends, query: query)
        guard let middle else { return nil }
        let points = [start] + (query.isCombat ? [] : middle.crossings) + [goal]
        var path = NavigationPath(
            waypoints: NavigationStraightLine.thinned(points, height: query.bodyHeight),
            doorCrossings: [],
            stats: NavigationPathStats(
                nodesExpanded: 0, corridorTriangleCount: middle.corridor.count
            ),
            corridor: middle.corridor, cellSequences: cellSequences(of: middle.corridor),
            target: ends.goal ?? query.target
        )
        path.isIncomplete = ends.isIncomplete
        if query.startHeading != nil || query.goalFacing != nil {
            path.slopes = NavigationPathSmoothing.slopes(
                of: path.waypoints, query: query, graph: self
            )
        }
        return path
    }

    /// The middle line of an ordinary request, when both side lines pass too. It does not
    /// look at doors: the walker meets them on its way.
    private func plainLine(
        between ends: NavigationProjectedEndpoints, query: NavigationPathQuery
    ) -> NavigationLineWalk? {
        let isLarge = query.largeActor
            || query.capsuleRadius >= NavigationStraightLine.largeRadius
        func fits(_ step: NavigationLineStep) -> Bool {
            !(isLarge && step.into.flags.contains(.noLargeCreatures))
        }
        let (start, goal) = (ends.start.position, ends.target.position)
        guard
            query.avoidZones.isEmpty, !query.asksFacing, query.flight == nil,
            let middle = line(from: start, on: ends.start.triangle, to: goal, crosses: {
                !$0.isSpecialLink && !$0.touchesWater && fits($0)
            }),
            middle.corridor.last == ends.target.triangle
        else { return nil }
        let sides = NavigationStraightLine.sides(
            from: start, to: goal, offset: NavigationStraightLine.sideShare * query.capsuleRadius,
            pull: NavigationStraightLine.pullShare * query.capsuleRadius
        )
        let passes = sides.allSatisfy { side in
            guard
                let first = line(
                    from: start, on: ends.start.triangle, to: side.start, crosses: fits
                ),
                let node = first.corridor.last
            else { return false }
            return line(from: side.start, on: node, to: side.end, crosses: fits) != nil
        }
        return passes ? middle : nil
    }

    /// The middle line of a fighter's request, when both side lines pass too
    /// (docs/skyrim/ai/navigation-off-mesh.md#combat-paths).
    private func combatLine(
        between ends: NavigationProjectedEndpoints, query: NavigationPathQuery
    ) -> NavigationLineWalk? {
        guard !query.combat.skipsStraightLine else { return nil }
        let (start, goal) = (ends.start.position, ends.target.position)
        let sides = NavigationStraightLine.sides(
            from: start, to: goal, offset: query.capsuleRadius, pull: 0
        )
        guard
            !(sides + [(start, goal)]).contains(where: { query.meetsZone(from: $0, to: $1) }),
            let middle = line(from: start, on: ends.start.triangle, to: goal, crosses: { step in
                query.water.enters(water: step.into.flags.contains(.water))
                    && !(query.largeActor && step.into.flags.contains(.noLargeCreatures))
                    && obstacleCost(entering: step.node, query: query) != nil
            }),
            let last = middle.corridor.last.flatMap(triangle),
            abs(NavigationGeometry.closestPoint(on: last, to: goal).z - goal.z)
            < NavigationPartialPath.heightReach
        else { return nil }
        let passes = sides.allSatisfy { side in
            triangle(holding: side.start).flatMap { line(from: side.start, on: $0, to: side.end) }
                != nil
        }
        return passes ? middle : nil
    }
}

nonisolated extension NavigationPathQuery {
    /// The request takes the search of a fighter, and not the one of a flight or a walk.
    var usesCombatSearch: Bool {
        isCombat && flight == nil
    }

    /// The segment runs through an avoid zone the fighter does not stand in.
    func meetsZone(from first: SIMD3<Float>, to second: SIMD3<Float>) -> Bool {
        avoidZones.contains { zone in
            NavigationZonePart(of: zone, from: first, to: second) != nil
                && simd_distance(start, zone.start) >= zone.radius
        }
    }
}

nonisolated extension NavigationTriangleVertices {
    /// The side through which a line from `origin` leaves the triangle, and the point there on
    /// the side. Nil for a line of no length.
    func exit(from origin: SIMD2<Float>, toward direction: SIMD2<Float>)
        -> (side: Int, point: SIMD3<Float>)?
    {
        let corners = [first, second, third]
        let flat = corners.map { SIMD2($0.x, $0.y) }
        let turn = NavigationGeometry.cross(flat[1] - flat[0], flat[2] - flat[0])
        var best: (side: Int, share: Float)?
        for side in 0 ..< 3 {
            let edge = flat[(side + 1) % 3] - flat[side]
            // Above 0 when the line runs out of the triangle over this side.
            let outward = NavigationGeometry.cross(direction, edge) * (turn < 0 ? -1 : 1)
            guard outward > 0 else { continue }
            let share = NavigationGeometry.cross(flat[side] - origin, edge)
                / NavigationGeometry.cross(direction, edge)
            if share < best?.share ?? .infinity {
                best = (side, share)
            }
        }
        guard let best else { return nil }
        let crossing = origin + direction * best.share
        let edge = flat[(best.side + 1) % 3] - flat[best.side]
        let length = simd_length_squared(edge)
        let part = length > 0
            ? simd_clamp(simd_dot(crossing - flat[best.side], edge) / length, 0, 1) : 0
        let from = corners[best.side]
        return (best.side, from + (corners[(best.side + 1) % 3] - from) * part)
    }
}
