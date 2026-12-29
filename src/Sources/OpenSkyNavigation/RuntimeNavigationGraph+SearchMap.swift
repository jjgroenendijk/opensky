// The triangles of a searched area and those a member of the group sees.
// See docs/skyrim/combat/search.md#the-shared-map.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

nonisolated extension RuntimeNavigationGraph {
    /// The triangles with their centre in `area`, in a fixed order.
    public func searchTiles(in area: NavigationSearchArea) -> [NavigationSearchTile] {
        let home = homeCell(of: area.centre)
        let centre = SIMD2(area.centre.x, area.centre.y)
        var tiles: [NavigationSearchTile] = []
        for mesh in navmeshes.values
            where mesh.cell.sharesSpace(with: home) && mesh.covers(centre, margin: area.radius)
        {
            for (index, triangle) in mesh.triangles.enumerated()
                where !triangle.isDegenerate && !triangle.flags.contains(.overlapping)
                && area.holds(triangle.centroid)
            {
                let id = NavigationTriangleID(navmesh: mesh.formID, triangle: index)
                tiles.append(NavigationSearchTile(
                    id: id, centre: triangle.centroid,
                    openEdges: Self.sides.count { hasStep(from: id, across: $0) }
                ))
            }
        }
        return tiles.sorted { $0.id < $1.id }
    }

    private static let sides = 0 ..< 3

    /// The navmesh point below a place, or the nearest one when none holds it.
    public func nearestGround(to point: SIMD3<Float>) -> SIMD3<Float>? {
        (landing(of: point) ?? nearest(to: point))?.position
    }

    /// The triangles of `tiles` that a member sees. A walk from the centre of a triangle to the
    /// member shows every triangle on it.
    public func seenTiles(
        of tiles: [NavigationSearchTile], by eye: NavigationSearchEye, within reach: Float
    ) -> Set<NavigationTriangleID> {
        guard let own = triangle(holding: eye.feet) else { return [] }
        let map = Set(tiles.map(\.id))
        let meshes = Set(tiles.map(\.id.navmesh))
        var seen: Set<NavigationTriangleID> = []
        for tile in tiles where !seen.contains(tile.id) && eye.faces(tile.centre, within: reach) {
            guard
                let walk = line(from: tile.centre, on: tile.id, to: eye.feet, crosses: {
                    meshes.contains($0.node.navmesh)
                }),
                walk.corridor.last == own
            else { continue }
            seen.formUnion(map.intersection(walk.corridor))
        }
        return seen
    }
}

nonisolated extension CellSceneLocation {
    /// Two outdoor cells are one space, because only one worldspace is loaded at a time.
    fileprivate func sharesSpace(with other: Self) -> Bool {
        switch (self, other) {
        case (.exterior, .exterior): true
        case let (.interior(own), .interior(their)): own == their
        default: false
        }
    }
}
