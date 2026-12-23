// The triangle that holds a point, as the game finds it: the point lies inside it seen from
// above. See docs/skyrim/ai/navigation-off-mesh.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

nonisolated extension RuntimeNavigationGraph {
    /// The search ends at the first triangle this near in height.
    static let closeHeight: Float = 40

    /// The cell a point belongs to: the loaded interior, else the grid square of its X and Y.
    public func homeCell(of point: SIMD3<Float>) -> CellSceneLocation {
        let interior = installedCells.keys.first { location in
            if case .interior = location {
                return true
            }
            return false
        }
        return interior ?? .exterior(CellCoordinate(containing: point))
    }

    /// The triangle of the point's own cell that holds it, the nearest in height; nil when
    /// the point is off the navmesh.
    public func triangle(holding point: SIMD3<Float>) -> NavigationTriangleID? {
        let cell = cellNavmeshes[homeCell(of: point)] ?? []
        return triangle(holding: point, in: cell.compactMap { navmeshes[$0] })
    }

    func triangle(
        holding point: SIMD3<Float>, in meshes: [RuntimeNavigationMesh]
    ) -> NavigationTriangleID? {
        let flat = SIMD2(point.x, point.y)
        var best: (triangle: NavigationTriangleID, gap: Float)?
        for mesh in meshes where mesh.covers(flat, margin: 0) {
            for index in mesh.triangles.indices {
                let triangle = mesh.triangles[index]
                guard
                    !triangle.isDegenerate, !triangle.flags.contains(.overlapping),
                    triangle.vertices.holds(flat)
                else { continue }
                let ground = NavigationGeometry.closestPoint(on: triangle, to: point)
                let gap = abs(ground.z - point.z)
                let found = NavigationTriangleID(navmesh: mesh.formID, triangle: index)
                if gap < Self.closeHeight {
                    return found
                }
                if best.map({ gap < $0.gap }) ?? true {
                    best = (found, gap)
                }
            }
        }
        return best?.triangle
    }

    /// The point of the triangle that holds `point`, at navmesh height.
    public func ground(under point: SIMD3<Float>) -> SIMD3<Float>? {
        triangle(holding: point).flatMap { node in
            triangle(node).map { NavigationGeometry.closestPoint(on: $0, to: point) }
        }
    }
}

nonisolated extension NavigationTriangleVertices {
    /// The point lies inside or on an edge, seen from above.
    func holds(_ point: SIMD2<Float>) -> Bool {
        let corners = [first, second, third].map { SIMD2($0.x, $0.y) }
        let sides = (0 ..< 3).map { side in
            NavigationGeometry.cross(
                corners[(side + 1) % 3] - corners[side], point - corners[side]
            )
        }
        return sides.allSatisfy { $0 >= 0 } || sides.allSatisfy { $0 <= 0 }
    }
}
