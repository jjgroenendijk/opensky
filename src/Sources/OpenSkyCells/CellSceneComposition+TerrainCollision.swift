// The terrain as collision for the physics steps. The game builds each cell's land into
// its collision; OpenSky builds the quads under a query on demand. See
// docs/skyrim/physics/collision-world.md.

public import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyTerrain
import simd

nonisolated extension CellSceneComposition {
    /// The land height an actor under the land is put back on: also in a hidden quad.
    public func landHeight(at position: SIMD2<Float>) -> Float? {
        let coordinate = CellGridManager.cellCoordinate(
            for: SIMD3<Float>(position.x, position.y, 0)
        )
        guard let cell = cells[coordinate] else { return nil }
        return cell.terrainHeightField?.landHeight(at: position) ?? cell.heightWithoutLandscape
    }

    /// One two-triangle shape for each terrain quad under `bounds`, over the resident cells.
    public func terrainCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        guard bounds.min.isFiniteVector, bounds.max.isFiniteVector else { return [] }
        let lower = SIMD2(bounds.min.x, bounds.min.y)
        let upper = SIMD2(bounds.max.x, bounds.max.y)
        let first = CellGridManager.cellCoordinate(for: bounds.min)
        let last = CellGridManager.cellCoordinate(for: bounds.max)
        var shapes: [StaticCollisionShape] = []
        for y in first.y ... last.y {
            for x in first.x ... last.x {
                guard let field = cells[CellCoordinate(x: x, y: y)]?.terrainHeightField else {
                    continue
                }
                for quad in field.quads(from: lower, to: upper) {
                    let shape = StaticCollisionShape(terrain: quad)
                    if shape.bounds.overlaps(bounds) { shapes.append(shape) }
                }
            }
        }
        return shapes
    }
}

nonisolated extension StaticCollisionShape {
    /// The terrain has no placed reference, so the shape names none.
    init(terrain quad: TerrainQuad) {
        let corners = quad.corners
        self.init(
            reference: FormID(0),
            transform: matrix_identity_float4x4,
            geometry: .triangleSoup(vertices: corners, indices: [0, 1, 2, 0, 2, 3]),
            bounds: ModelBounds(
                min: corners.dropFirst().reduce(corners[0]) { simd_min($0, $1) },
                max: corners.dropFirst().reduce(corners[0]) { simd_max($0, $1) }
            ),
            material: quad.material
        )
    }
}
