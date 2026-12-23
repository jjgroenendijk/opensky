// The path of an actor in cells that are not loaded: straight lines over the centres of the
// navmeshes on its route, and through the load doors between them
// (docs/skyrim/actors/unloaded-actors.md#moving-while-unloaded).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

nonisolated public struct NavmeshOutlinePoint: Equatable, Sendable {
    public let point: SIMD3<Float>
    public let location: NavmeshLocation
    /// The walker comes out of a load door here.
    public let isArrival: Bool

    public init(point: SIMD3<Float>, location: NavmeshLocation, isArrival: Bool = false) {
        self.point = point
        self.location = location
        self.isArrival = isArrival
    }
}

nonisolated extension NavmeshRouteMap {
    /// The points after `start`, the last being `goal`. Nil when no route joins the two
    /// through doors that `passes` allows.
    public func outline(
        from start: NavigationRouteEnd, to goal: NavigationRouteEnd, passes: (FormID) -> Bool
    ) -> [NavmeshOutlinePoint]? {
        guard
            let area = areas[start.navmesh], area == areas[goal.navmesh],
            isOpen(goal.navmesh, from: start.navmesh, passes: passes),
            let steps = route(from: start, to: goal, doorCost: { passes($0) ? 0 : nil }),
            let last = nodes[goal.navmesh]?.location
        else { return nil }
        var points: [NavmeshOutlinePoint] = []
        for (before, step) in zip(steps, steps.dropFirst()) {
            guard let node = nodes[step.navmesh], let previous = nodes[before.navmesh] else {
                return nil
            }
            guard let door = step.door else {
                points.append(NavmeshOutlinePoint(point: node.centre, location: node.location))
                continue
            }
            guard let near = nearPoint(of: door), let far = farSide(of: door) else { return nil }
            points.append(NavmeshOutlinePoint(point: near, location: previous.location))
            points.append(NavmeshOutlinePoint(
                point: far.position, location: node.location, isArrival: true
            ))
        }
        points.append(NavmeshOutlinePoint(point: goal.point, location: last))
        return points
    }

    /// False when every way out of the goal's interiors is a door the walker may not pass. It
    /// spares a search over the whole world for a locked house.
    private func isOpen(
        _ goal: FormID, from start: FormID, passes: (FormID) -> Bool
    ) -> Bool {
        var seen: Set<FormID> = [goal]
        var waiting = [goal]
        while let navmesh = waiting.popLast() {
            guard navmesh != start, let node = nodes[navmesh] else { return navmesh == start }
            guard case .interior = node.location else { return true }
            let outside = node.doors.compactMap { door -> FormID? in
                guard let far = doors[door]?.destination, passes(far) else { return nil }
                return doorNavmeshes[far]
            }
            for next in node.edgeLinks + node.preferredEdgeLinks + outside
                where seen.insert(next).inserted
            {
                waiting.append(next)
            }
        }
        return false
    }
}
