// The open edges of the loaded navmeshes, joined into chains and moved to the walkable side,
// which a walker's velocity-obstacle steering must not cross. See
// docs/skyrim/ai/velocity-obstacles.md#open-navmesh-edges.

import OpenSkyFormatsESM
import simd

/// One open edge, with the walkable side on its left seen from above.
nonisolated struct NavigationOpenEdge: Equatable, Sendable {
    /// The vertex numbers in the navmesh.
    let first: UInt16
    let last: UInt16
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    /// The index of the triangle it belongs to.
    var triangle = 0
}

nonisolated extension RuntimeNavigationGraph {
    /// The open edges closer than `reach` to `point` whose walkable side faces it, as chains
    /// moved by `inset` to that side. Each chain runs with the walkable side on its left.
    public func openEdgeChains(
        near point: SIMD3<Float>, reach: Float, inset: Float
    ) -> [[SIMD2<Float>]] {
        guard reach > 0 else { return [] }
        return navmeshes.keys.sorted().flatMap { formID -> [[SIMD2<Float>]] in
            guard
                let mesh = navmeshes[formID],
                mesh.covers(SIMD2(point.x, point.y), margin: reach)
            else { return [] }
            let kept = mesh.openEdges().filter {
                $0.faces(point) && $0.distance(to: point) < reach
            }
            return NavigationEdgeChain.chains(of: kept)
                .map { NavigationEdgeChain.moved($0, by: inset) }
                .filter { $0.count > 1 }
        }
    }

    /// An edge borders nothing and links to no other navmesh.
    static func isOpen(_ side: Int, of triangle: RuntimeNavigationTriangle) -> Bool {
        let links: [NavmeshGeometry.TriangleFlags] = [.edge01Link, .edge12Link, .edge20Link]
        return triangle.neighbors[side] < 0 && !triangle.flags.contains(links[side])
    }
}

nonisolated extension NavigationOpenEdge {
    var direction: SIMD2<Float> {
        SIMD2(end.x - start.x, end.y - start.y)
    }

    /// The point is on the walkable side, seen from above.
    func faces(_ point: SIMD3<Float>) -> Bool {
        NavigationGeometry.cross(direction, SIMD2(point.x - start.x, point.y - start.y)) > 0
    }

    func nearestPoint(to point: SIMD3<Float>) -> SIMD3<Float> {
        let along = end - start
        let length = simd_length_squared(along)
        let share = length > 0 ? min(max(simd_dot(point - start, along) / length, 0), 1) : 0
        return start + along * share
    }

    func distance(to point: SIMD3<Float>) -> Float {
        simd_distance(point, nearestPoint(to: point))
    }
}

nonisolated extension RuntimeNavigationMesh {
    /// The point lies within the mesh's flat bounds grown by `margin`.
    func covers(_ point: SIMD2<Float>, margin: Float) -> Bool {
        all(point .>= flatBounds.minimum - margin) && all(point .<= flatBounds.maximum + margin)
    }

    /// The edges with no neighbour. Steering leaves out those of deleted triangles.
    func openEdges(withDeleted: Bool = false) -> [NavigationOpenEdge] {
        triangles.enumerated().flatMap { index, triangle -> [NavigationOpenEdge] in
            guard
                withDeleted || !triangle.flags.contains(.deleted), !triangle.isDegenerate
            else { return [] }
            let corners = [
                triangle.vertices.first, triangle.vertices.second, triangle.vertices.third
            ]
            let numbers = triangle.vertexNumbers
            let turn = NavigationGeometry.cross(
                SIMD2(corners[1].x - corners[0].x, corners[1].y - corners[0].y),
                SIMD2(corners[2].x - corners[0].x, corners[2].y - corners[0].y)
            )
            let open = (0 ..< 3).filter { RuntimeNavigationGraph.isOpen($0, of: triangle) }
            return open.map { side in
                let (from, to) = turn > 0 ? (side, (side + 1) % 3) : ((side + 1) % 3, side)
                return NavigationOpenEdge(
                    first: numbers[from], last: numbers[to], start: corners[from], end: corners[to],
                    triangle: index
                )
            }
        }
    }
}

nonisolated enum NavigationEdgeChain {
    /// An edge with this flat length or less counts as missing at a corner.
    static let shortestEdge: Float = 0.1
    /// Below this sine of the turn, two edges count as one straight line.
    static let straightSine: Float = 0.1
    /// An outer corner with a wider turn gets three points.
    static let sharpCosine = Float(0.5).squareRoot()

    /// The edges joined where one ends at the first vertex of the next. A closed ring has no
    /// first edge, so it is left out.
    static func chains(of edges: [NavigationOpenEdge]) -> [[NavigationOpenEdge]] {
        let next = Dictionary(edges.map { ($0.first, $0) }) { first, _ in first }
        let ends = Set(edges.map(\.last))
        return edges.filter { !ends.contains($0.first) }.map { head in
            var chain = [head]
            var visited: Set<UInt16> = [head.first]
            while
                let edge = next[chain[chain.count - 1].last],
                visited.insert(edge.first).inserted
            {
                chain.append(edge)
            }
            return chain
        }
    }

    /// The chain's points at `distance` on the walkable side.
    static func moved(_ chain: [NavigationOpenEdge], by distance: Float) -> [SIMD2<Float>] {
        guard let head = chain.first else { return [] }
        let vertices = [head.start] + chain.map(\.end)
        let directions = chain.map { edge -> SIMD2<Float>? in
            let length = simd_length(edge.direction)
            return length > shortestEdge ? edge.direction / length : nil
        }
        return vertices.indices.flatMap { index -> [SIMD2<Float>] in
            let vertex = SIMD2(vertices[index].x, vertices[index].y)
            let before = index > 0 ? directions[index - 1] : nil
            let after = index < directions.count ? directions[index] : nil
            return corner(from: before, to: after).map { vertex + $0 * distance }
        }
    }

    /// The offsets of a corner's points, in units of the chain's distance.
    private static func corner(
        from before: SIMD2<Float>?, to after: SIMD2<Float>?
    ) -> [SIMD2<Float>] {
        switch (before, after) {
        case (nil, nil):
            return []
        case let (nil, after?):
            return [-after, simd_normalize(left(of: after) - after), left(of: after)]
        case let (before?, nil):
            return [left(of: before), simd_normalize(left(of: before) + before), before]
        case let (before?, after?):
            let sine = NavigationGeometry.cross(before, after)
            let cosine = simd_dot(before, after)
            if abs(sine) <= straightSine {
                return [left(of: before)]
            }
            let middle = left(of: before) + left(of: after)
            if sine < 0, cosine < sharpCosine {
                return [left(of: before), simd_normalize(middle), left(of: after)]
            }
            return [middle / (1 + cosine)]
        }
    }

    private static func left(of direction: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(-direction.y, direction.x)
    }
}
