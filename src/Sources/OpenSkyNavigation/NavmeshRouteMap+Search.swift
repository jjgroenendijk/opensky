// The search over whole navmeshes, before the triangle search, with the costs of
// docs/skyrim/formats/navmesh.md#how-the-game-uses-an-entry.

import HeapModule
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// A point on a navmesh: where a route starts or ends.
nonisolated public struct NavigationRouteEnd: Equatable, Sendable {
    public let navmesh: FormID
    public let point: SIMD3<Float>

    public init(navmesh: FormID, point: SIMD3<Float>) {
        self.navmesh = navmesh
        self.point = point
    }
}

/// One navmesh of a route, and the door of the navmesh before it that leads here.
nonisolated public struct NavigationRouteStep: Equatable, Sendable {
    public let navmesh: FormID
    public let door: FormID?

    public init(navmesh: FormID, door: FormID? = nil) {
        self.navmesh = navmesh
        self.door = door
    }
}

nonisolated private struct RouteEntry: Comparable {
    let estimate: Float
    let navmesh: FormID

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.estimate != rhs.estimate
            ? lhs.estimate < rhs.estimate : lhs.navmesh.rawValue < rhs.navmesh.rawValue
    }
}

nonisolated extension NavmeshRouteMap {
    static let neighbourFactor: Float = 3
    static let preferredNeighbourFactor: Float = 1
    static let lowestShareFactor: Float = 0.1
    static let doorFactor: Float = 3
    static let doorPassCost: Float = 1
    static let estimateFactor: Float = 0.1
    /// Bounds the work of one route; a longer one fails, and the triangle search runs alone.
    static let expansionLimit = 50000

    /// The cheapest route from `start` to `goal`, start navmesh first. Nil when no route
    /// joins them. A door in `refused` is never used.
    public func route(
        from start: NavigationRouteEnd, to goal: NavigationRouteEnd, refused: Set<FormID> = []
    ) -> [NavigationRouteStep]? {
        route(from: start, to: goal) { refused.contains($0) ? nil : 0 }
    }

    /// The same, where `doorCost` gives the extra cost of each door, or nil to refuse it.
    public func route(
        from start: NavigationRouteEnd,
        to goal: NavigationRouteEnd,
        doorCost: (FormID) -> Float?
    ) -> [NavigationRouteStep]? {
        guard nodes[start.navmesh] != nil, nodes[goal.navmesh] != nil else { return nil }
        if !pathing.paths.isEmpty, let joined = roadMarkerRoute(from: start, to: goal, doorCost) {
            return joined
        }
        var search = RouteSearch(map: self, start: start, goal: goal)
        return search.run(doorCost: doorCost)
    }

    /// The game's search: each end searches until it reaches the other end or a road-marker
    /// navmesh, and two halves that stop at markers join through the `NVPP` path between them.
    /// Nil when either half finds nothing, so the plain search runs instead.
    private func roadMarkerRoute(
        from start: NavigationRouteEnd, to goal: NavigationRouteEnd,
        _ doorCost: (FormID) -> Float?
    ) -> [NavigationRouteStep]? {
        var forward = RouteSearch(map: self, start: start, goal: goal, stopsAtRoadMarkers: true)
        guard let ahead = forward.run(doorCost: doorCost) else { return nil }
        if ahead.last?.navmesh == goal.navmesh {
            return ahead
        }
        var backward = RouteSearch(map: self, start: goal, goal: start, stopsAtRoadMarkers: true)
        guard let behind = backward.run(doorCost: doorCost) else { return nil }
        let returning = reversed(behind)
        if returning.first?.navmesh == start.navmesh {
            return returning
        }
        return joined(ahead, returning)
    }

    /// Where a route stands inside a navmesh: the real point at either end, else its centre.
    func point(of navmesh: FormID, ends: (start: NavigationRouteEnd, goal: NavigationRouteEnd))
        -> SIMD3<Float>?
    {
        if navmesh == ends.goal.navmesh {
            return ends.goal.point
        }
        if navmesh == ends.start.navmesh {
            return ends.start.point
        }
        return nodes[navmesh]?.centre
    }

    /// The far side of a door: the arrival marker its `XTEL` names, else the far door, and
    /// the navmesh that holds the far door.
    func farSide(of door: FormID) -> (position: SIMD3<Float>, navmesh: FormID)? {
        guard
            let near = doors[door], let far = doors[near.destination],
            let navmesh = doorNavmeshes[near.destination]
        else { return nil }
        return (near.arrival ?? far.position, navmesh)
    }

    /// Where a walker uses a door: the arrival marker in front of it, which the far door's
    /// `XTEL` names. The door itself often stands in a wall.
    public func nearPoint(of door: FormID) -> SIMD3<Float>? {
        guard let near = doors[door] else { return nil }
        return doors[near.destination]?.arrival ?? near.position
    }

    func sameSpace(_ first: FormID, _ second: FormID) -> Bool {
        switch (nodes[first]?.location, nodes[second]?.location) {
        case let (.exterior(one, _, _), .exterior(two, _, _)): one == two
        case let (.interior(one), .interior(two)): one == two
        default: false
        }
    }
}

/// How the search reached a navmesh: from which one, and through which door.
nonisolated private struct RouteLink {
    let parent: FormID
    let door: FormID?
}

nonisolated private struct RouteSearch {
    let map: NavmeshRouteMap
    let ends: (start: NavigationRouteEnd, goal: NavigationRouteEnd)
    var costs: [FormID: Float] = [:]
    var cameFrom: [FormID: RouteLink] = [:]
    var closed: Set<FormID> = []
    var open = Heap<RouteEntry>()
    let stopsAtRoadMarkers: Bool

    init(
        map: NavmeshRouteMap, start: NavigationRouteEnd, goal: NavigationRouteEnd,
        stopsAtRoadMarkers: Bool = false
    ) {
        self.map = map
        ends = (start, goal)
        self.stopsAtRoadMarkers = stopsAtRoadMarkers
    }

    mutating func run(doorCost: (FormID) -> Float?) -> [NavigationRouteStep]? {
        costs[ends.start.navmesh] = 0
        open.insert(RouteEntry(estimate: 0, navmesh: ends.start.navmesh))
        while let entry = open.popMin(), closed.count < NavmeshRouteMap.expansionLimit {
            guard closed.insert(entry.navmesh).inserted else { continue }
            if entry.navmesh == ends.goal.navmesh || isStop(entry.navmesh) {
                return steps(to: entry.navmesh)
            }
            expand(entry.navmesh, doorCost: doorCost)
        }
        return nil
    }

    private mutating func expand(_ navmesh: FormID, doorCost: (FormID) -> Float?) {
        guard
            let node = map.nodes[navmesh], let base = costs[navmesh],
            let from = map.point(of: navmesh, ends: ends)
        else { return }
        let share = max(1 - node.preferredShare, NavmeshRouteMap.lowestShareFactor)
        for (links, factor) in [
            (node.edgeLinks, NavmeshRouteMap.neighbourFactor),
            (node.preferredEdgeLinks, NavmeshRouteMap.preferredNeighbourFactor)
        ] {
            for next in links {
                guard let to = map.point(of: next, ends: ends) else { continue }
                relax(
                    next, cost: base + simd_distance(from, to) * share * factor,
                    link: RouteLink(parent: navmesh, door: nil)
                )
            }
        }
        for door in node.doors {
            guard
                let extra = doorCost(door),
                let near = map.doors[door]?.position, let far = map.farSide(of: door),
                let to = map.point(of: far.navmesh, ends: ends)
            else { continue }
            let legs = simd_distance(from, near) + simd_distance(far.position, to)
            relax(
                far.navmesh,
                cost: base + legs * NavmeshRouteMap.doorFactor + NavmeshRouteMap.doorPassCost
                    + extra,
                link: RouteLink(parent: navmesh, door: door)
            )
        }
    }

    private mutating func relax(_ next: FormID, cost: Float, link: RouteLink) {
        guard !closed.contains(next), cost < costs[next] ?? .infinity else { return }
        costs[next] = cost
        cameFrom[next] = link
        open.insert(RouteEntry(estimate: cost + estimate(next), navmesh: next))
    }

    private func estimate(_ navmesh: FormID) -> Float {
        guard
            map.sameSpace(navmesh, ends.goal.navmesh),
            let point = map.point(of: navmesh, ends: ends)
        else { return 0 }
        return simd_distance(point, ends.goal.point) * NavmeshRouteMap.estimateFactor
    }

    private func isStop(_ navmesh: FormID) -> Bool {
        stopsAtRoadMarkers && navmesh != ends.start.navmesh
            && map.nodes[navmesh]?.isRoadMarker == true
    }

    private func steps(to last: FormID) -> [NavigationRouteStep] {
        var result: [NavigationRouteStep] = []
        var current = last
        while current != ends.start.navmesh, let link = cameFrom[current] {
            result.append(NavigationRouteStep(navmesh: current, door: link.door))
            current = link.parent
        }
        result.append(NavigationRouteStep(navmesh: current, door: nil))
        return result.reversed()
    }
}
