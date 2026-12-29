// What exterior ground is made of, at each corner of each terrain quad. LAND has no Havok
// material, so each painted LTEX names a MATT (docs/skyrim/formats/land.md).

public import OpenSkyFormatsESM

nonisolated public struct TerrainSurfaceMaterials: Equatable, Sendable {
    /// One MATT FormID per vertex of each quadrant, the quadrants one after another. Two
    /// quadrants share an edge but each paints it with its own textures.
    private let materials: [FormID?]

    /// The material at one corner of a terrain quad, `east` and `north` 0 or 1. The quad's
    /// quadrant decides which textures count.
    public func material(column: Int, row: Int, east: Int, north: Int) -> FormID? {
        let quads = TerrainMeshBuilder.quadrantDimension - 1
        let last = 2 * quads - 1
        let column = min(max(column, 0), last)
        let row = min(max(row, 0), last)
        let quadrant = (row / quads) * 2 + column / quads
        return materials[
            (quadrant * TerrainMeshBuilder.quadrantDimension + row % quads + north)
                * TerrainMeshBuilder.quadrantDimension + column % quads + east
        ]
    }

    private struct Quadrant {
        let base: FormID
        let layers: [TerrainMeshBuilder.Layer]

        /// The painted layer with the highest opacity, or the base texture when no layer is
        /// above what the layers leave of it.
        func winningTexture(at position: Int) -> FormID {
            var best = (texture: base, weight: Float(1))
            for layer in layers where position < layer.opacities.count {
                best.weight -= layer.opacities[position]
            }
            for layer in layers where position < layer.opacities.count {
                let opacity = layer.opacities[position]
                if opacity > best.weight { best = (layer.texture, opacity) }
            }
            return best.texture
        }
    }

    /// Builds the grid for one LAND. Returns nil when no texture in it names a material.
    public static func build(
        land: Land,
        materialTypes: MaterialTypeIndex
    ) -> TerrainSurfaceMaterials? {
        let count = TerrainMeshBuilder.quadrantDimension * TerrainMeshBuilder.quadrantDimension
        let materials = (UInt8(0) ... 3).flatMap { index in
            let quadrant = quadrant(index, in: land)
            return (0 ..< count).map {
                materialTypes.material(forLandTexture: quadrant.winningTexture(at: $0))
            }
        }
        guard materials.contains(where: { $0 != nil }) else { return nil }
        return TerrainSurfaceMaterials(materials: materials)
    }

    private static func quadrant(_ index: UInt8, in land: Land) -> Quadrant {
        Quadrant(
            base: land.baseTexture(quadrant: index),
            layers: land.layers
                .filter { $0.quadrant == index }
                .sorted { $0.layer < $1.layer }
                .map {
                    TerrainMeshBuilder.Layer(
                        texture: $0.texture,
                        opacities: TerrainMeshBuilder.denseOpacities($0.alphas)
                    )
                }
        )
    }
}
