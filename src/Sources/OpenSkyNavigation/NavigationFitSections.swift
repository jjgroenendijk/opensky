// Splits a corridor where the walker jumps down a ledge or enters or leaves water.
// See docs/skyrim/ai/path-fitting.md#sections.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

/// The side of a triangle that leads into another one.
nonisolated struct NavigationBorder {
    let first: SIMD3<Float>
    let second: SIMD3<Float>
    let isLedgeDown: Bool
}

nonisolated extension RuntimeNavigationGraph {
    func border(
        from node: NavigationTriangleID, to next: NavigationTriangleID
    ) -> NavigationBorder? {
        guard let mesh = mesh(containing: node), let triangle = mesh.triangle(node.triangle) else {
            return nil
        }
        let links: [NavmeshGeometry.TriangleFlags] = [.edge01Link, .edge12Link, .edge20Link]
        for side in 0 ..< 3 where triangle.neighbors[side] >= 0 {
            let index = Int(triangle.neighbors[side])
            var target = NavigationTriangleID(navmesh: node.navmesh, triangle: index)
            var isLedgeDown = false
            if triangle.flags.contains(links[side]) {
                guard mesh.edgeLinks.indices.contains(index) else { continue }
                let link = mesh.edgeLinks[index]
                target = NavigationTriangleID(navmesh: link.navmesh, triangle: Int(link.triangle))
                isLedgeDown = link.type == .ledgeDown
            }
            guard target == next else { continue }
            let (first, second) = Self.edge(side, of: triangle)
            return NavigationBorder(first: first, second: second, isLedgeDown: isLedgeDown)
        }
        return nil
    }
}

nonisolated struct FitSections {
    private static let secondStep: Float = 1.5

    private(set) var sections: [FitSection] = []
    /// The sections that end in a jump down.
    private(set) var jumps: Set<Int> = []
    /// Each crossed edge with the two triangles it lies between.
    private(set) var crossed: [(crossing: NavigationCrossing, border: NavigationBorder)] = []

    private let walk: FitWalk

    init(
        _ corridor: [NavigationTriangleID], from start: FitPlace, to goal: FitPlace, walk: FitWalk
    ) {
        self.walk = walk
        var here = FitSection(start: start, goal: goal, triangles: Array(corridor.prefix(1)))
        here.isWater = isWater(start.triangle)
        for (node, next) in zip(corridor, corridor.dropFirst()) {
            guard let border = walk.graph.border(from: node, to: next) else { continue }
            crossed.append((NavigationCrossing(node, next), border))
            let isSplit = border.isLedgeDown || isWater(node) != isWater(next)
            guard isSplit, let places = splitPlaces(border, from: node, to: next) else {
                here.edges.append((border.first, border.second))
                here.triangles.append(next)
                continue
            }
            if border.isLedgeDown {
                jumps.insert(sections.count)
            }
            close(&here, at: places.end)
            here = FitSection(start: places.start, goal: goal, triangles: [next], isFirst: false)
            here.isWater = isWater(places.start.triangle)
        }
        sections.append(here)
    }

    private mutating func close(_ section: inout FitSection, at end: FitPlace) {
        var closed = FitSection(
            start: section.start, goal: end, edges: section.edges, triangles: section.triangles,
            isFirst: section.isFirst, isLast: false
        )
        closed.isWater = section.isWater
        sections.append(closed)
    }

    private func isWater(_ node: NavigationTriangleID) -> Bool {
        walk.graph.triangle(node)?.flags.contains(.water) == true
    }

    /// Where the section before the border ends and the one after it starts; nil without room.
    private func splitPlaces(
        _ border: NavigationBorder, from node: NavigationTriangleID, to next: NavigationTriangleID
    ) -> (end: FitPlace, start: FitPlace)? {
        guard
            let far = walk.graph.border(from: next, to: node),
            let end = place(beside: border, in: node, across: next),
            let start = place(beside: far, in: next, across: node)
        else { return nil }
        return (end, start)
    }

    private func place(
        beside border: NavigationBorder, in node: NavigationTriangleID,
        across other: NavigationTriangleID
    ) -> FitPlace? {
        guard
            let inside = walk.graph.triangle(node)?.centroid,
            let outside = walk.graph.triangle(other)?.centroid
        else { return nil }
        let line = border.second - border.first
        let length = simd_length(SIMD2(line.x, line.y))
        guard length > NavigationGeometry.epsilon else { return nil }
        let along = SIMD2(line.x, line.y) / length
        var inward = SIMD2(-along.y, along.x)
        let toInside = SIMD2(inside.x - border.first.x, inside.y - border.first.y)
        if simd_dot(inward, toInside) < 0 {
            inward = -inward
        }
        let from = Self.crossing(of: border, between: inside, and: outside) * length
        let step = max(walk.query.capsuleRadius, 1)
        for count in 0 ... Int(length / step) + 1 {
            for side in count == 0 ? [Float(0)] : [-1, 1] {
                let reach = from + side * Float(count) * step
                guard reach >= 0, reach <= length else { continue }
                let start = FitPlace(
                    position: border.first + line * (reach / length), triangle: node
                )
                if let place = clearPlace(from: start, inward: inward, along: along, step: step) {
                    return place
                }
            }
        }
        return nil
    }

    /// The point one step inward when there is room for the walker round it.
    private func clearPlace(
        from start: FitPlace, inward: SIMD2<Float>, along: SIMD2<Float>, step: Float
    ) -> FitPlace? {
        guard
            let place = move(start, by: inward * step),
            move(place, by: inward * step) != nil
        else { return nil }
        let hasSides = [along, -along].allSatisfy { side in
            move(place, by: side * step)
                .flatMap { move($0, by: inward * step * Self.secondStep) } != nil
        }
        return hasSides ? place : nil
    }

    private func move(_ place: FitPlace, by way: SIMD2<Float>) -> FitPlace? {
        walk.line(
            from: place, to: SIMD2(place.position.x, place.position.y) + way
        )?.place
    }

    /// The share of the edge at which the line between two centres crosses it, else its middle.
    private static func crossing(
        of border: NavigationBorder, between inside: SIMD3<Float>, and outside: SIMD3<Float>
    ) -> Float {
        let edge = SIMD2(border.second.x - border.first.x, border.second.y - border.first.y)
        let way = SIMD2(outside.x - inside.x, outside.y - inside.y)
        let turn = NavigationGeometry.cross(edge, way)
        guard abs(turn) > NavigationGeometry.epsilon else { return 0.5 }
        let from = SIMD2(inside.x - border.first.x, inside.y - border.first.y)
        let share = NavigationGeometry.cross(from, way) / turn
        return (0 ... 1).contains(share) ? share : 0.5
    }
}
