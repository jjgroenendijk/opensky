// Searches without one fixed goal: the place of many that a path reaches first, the first spot
// that fits, and a straight walk for a body with a width.
// See docs/skyrim/combat/movement.md.

import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

nonisolated extension RuntimeNavigationGraph {
    /// The index in `goals` of the place the walker of `query` reaches first. Nil when no path
    /// reaches any.
    public func firstReached(_ query: NavigationPathQuery, among goals: [SIMD3<Float>]) -> Int? {
        guard let start = landing(of: query.start) else { return nil }
        var places: [NavigationTriangleID: [Int]] = [:]
        for (index, goal) in goals.enumerated() {
            guard let node = triangle(holding: goal) else { continue }
            places[node, default: []].append(index)
        }
        guard !places.isEmpty else { return nil }
        let found = Pathfinder.combatFlood(from: start, query: query, graph: self) { node, _ in
            places[node] != nil
        }
        return found.flatMap { places[$0] }?.min {
            simd_distance(goals[$0], query.start) < simd_distance(goals[$1], query.start)
        }
    }

    /// The middle of the first triangle whose middle `accepts` takes.
    public func firstSpot(
        _ query: NavigationPathQuery, search: NavigationSpotSearch? = nil,
        where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        guard let start = landing(of: query.start) else { return nil }
        let found = Pathfinder.combatFlood(
            from: start, query: query, graph: self, spots: search
        ) { node, centre in
            node != start.triangle && accepts(centre)
        }
        return found.flatMap { $0 == start.triangle ? nil : triangle($0) }?.centroid
    }

    /// How far a body of `radius` gets on the straight line from `start` to `goal`. A side of
    /// the body that is off the navmesh at the start is not checked.
    public func straightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> NavigationStraightWay {
        straightWay(from: start, to: goal, radius: radius, rules: .passesLinks)
    }

    private func straightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float,
        rules: NavigationLineRules
    ) -> NavigationStraightWay {
        guard let node = triangle(holding: start), let first = triangle(node) else { return .free }
        guard !first.flags.contains(.water) else { return .refused }
        let along = SIMD2(goal.x - start.x, goal.y - start.y)
        let length = simd_length(along)
        guard length > NavigationGeometry.epsilon else { return .free }
        let lines = [(start: start, end: goal)] + NavigationStraightLine.sides(
            from: start, to: goal, offset: radius, pull: 0
        )
        var free = Float.infinity
        for line in lines {
            guard let node = triangle(holding: line.start) else { continue }
            let walked = walk(from: line.start, on: node, to: line.end, rules: rules)
            guard !walked.isClear else { continue }
            free = min(free, simd_distance(
                SIMD2(walked.end.x, walked.end.y), SIMD2(line.start.x, line.start.y)
            ))
        }
        guard free < .infinity else { return .free }
        let share = min(max(free - radius, 0) / length, 1)
        return .stopped(at: start + (goal - start) * share)
    }

    /// Where a body of `radius` at `start` gets on its straight way to `goal`, on the ground of
    /// the navmesh. Water and a triangle under an obstacle count as an edge. It stays at
    /// `start` in water and next to an edge. Nil off the navmesh.
    public func straightPlace(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> SIMD3<Float>? {
        guard let node = triangle(holding: start) else { return nil }
        let rules: NavigationLineRules = [.passesLinks, .keepsToOpenGround]
        let place: SIMD3<Float>
        switch straightWay(from: start, to: goal, radius: radius, rules: rules) {
        case .free: place = goal
        case let .stopped(end): place = end
        case .refused: return start
        }
        guard place != start else { return start }
        return walk(from: start, on: node, to: place, rules: rules).end
    }

    /// The path through every point of `via` to the query's target. A leg without a path
    /// fails it all.
    public mutating func findPath(
        _ query: NavigationPathQuery, through via: [SIMD3<Float>],
        ground: NavigationGroundRay? = nil
    ) -> NavigationPathResult {
        var whole: NavigationPath?
        var from = query.start
        for goal in via + [query.target] {
            var leg = NavigationPathQuery(
                start: from, target: goal, capsuleRadius: query.capsuleRadius,
                largeActor: query.largeActor
            )
            leg.copyRules(of: query)
            if whole != nil {
                leg.combat.oldPath = []
            }
            let result = findPath(leg, ground: ground)
            guard case let .path(found) = result else { return result }
            guard !found.isIncomplete, let end = found.waypoints.last else {
                return .miss(.disconnected)
            }
            whole = whole?.joined(to: found) ?? found
            from = end
        }
        return whole.map { .path($0) } ?? .miss(.disconnected)
    }
}

nonisolated extension NavigationPathQuery {
    /// Takes every rule of `other` but its ends, its headings, and its goal.
    fileprivate mutating func copyRules(of other: NavigationPathQuery) {
        bodyHeight = other.bodyHeight
        isCombat = other.isCombat
        combat = other.combat
        opensDoors = other.opensDoors
        avoidsPreferred = other.avoidsPreferred
        water = other.water
        doors = other.doors
        avoidZones = other.avoidZones
        goalRadius = other.goalRadius
    }
}
