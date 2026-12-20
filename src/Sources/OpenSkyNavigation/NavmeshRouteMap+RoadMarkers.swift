// Joining the two halves of a navmesh search through the precomputed `NVPP` paths
// between road-marker navmeshes (docs/skyrim/formats/navmesh.md#how-the-game-uses-an-entry).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

nonisolated extension NavmeshRouteMap {
    /// A route found from its goal, turned to run from its start. Each door becomes the far
    /// door of the pair, the one a walker uses in this direction.
    func reversed(_ route: [NavigationRouteStep]) -> [NavigationRouteStep] {
        guard let last = route.last else { return [] }
        var result = [NavigationRouteStep(navmesh: last.navmesh)]
        for index in stride(from: route.count - 1, to: 0, by: -1) {
            let door = route[index].door.flatMap { doors[$0]?.destination }
            result.append(NavigationRouteStep(navmesh: route[index - 1].navmesh, door: door))
        }
        return result
    }

    /// The start half, then the path between its road marker and the goal half's, then the
    /// goal half. A navmesh the path shares with a half is kept once.
    func joined(
        _ ahead: [NavigationRouteStep], _ returning: [NavigationRouteStep]
    ) -> [NavigationRouteStep]? {
        guard let from = ahead.last?.navmesh, let to = returning.first?.navmesh else { return nil }
        if from == to {
            return ahead + returning.dropFirst()
        }
        guard let path = precomputedPath(from: from, to: to) else { return nil }
        let head = path.firstIndex(of: from).map { path.index(after: $0) } ?? path.startIndex
        let tail = path.lastIndex(of: to) ?? path.endIndex
        let middle = head < tail ? path[head ..< tail] : []
        return ahead + middle.map { NavigationRouteStep(navmesh: $0) } + returning
    }

    /// The `NVPP` path from one road-marker navmesh to another: path `i × count + j` runs from
    /// marker `i` to marker `j`.
    func precomputedPath(from: FormID, to: FormID) -> [FormID]? {
        guard
            let first = pathing.roadMarkers[from], let second = pathing.roadMarkers[to]
        else { return nil }
        let index = Int(first) * pathing.roadMarkers.count + Int(second)
        return pathing.paths.indices.contains(index) ? pathing.paths[index] : nil
    }
}
