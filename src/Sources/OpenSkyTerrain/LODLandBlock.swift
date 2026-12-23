// The land height of the world map's LOD: where a line straight down first meets a terrain
// block (docs/skyrim/ui/world-map.md#zoom).

import OpenSkyFormatsCore
import OpenSkyRendering
import OpenSkyRenderResources
import simd

/// One terrain block's triangles in world space, read once at the build.
nonisolated struct LODLandBlock: Sendable {
    struct Surface: Sendable {
        let corners: [SIMD3<Float>]
        let indices: [UInt16]
    }

    let bounds: ModelBounds?
    let surfaces: [Surface]

    init(bounds: ModelBounds?, surfaces: [Surface]) {
        self.bounds = bounds
        self.surfaces = surfaces
    }

    init(_ placement: RenderPlacement) {
        self.init(bounds: placement.bounds, surfaces: placement.model.meshes.map { mesh in
            let transform = placement.transform * mesh.localTransform
            return Surface(corners: mesh.restPositions().map { position in
                let moved = transform * SIMD4(position, 1)
                return SIMD3(moved.x, moved.y, moved.z)
            }, indices: mesh.triangleIndices())
        })
    }

    /// The highest point of the block on the vertical line through `point`.
    func height(at point: SIMD2<Float>) -> Float? {
        if let bounds {
            let low = SIMD2(bounds.min.x, bounds.min.y)
            let high = SIMD2(bounds.max.x, bounds.max.y)
            guard simd_clamp(point, low, high) == point else { return nil }
        }
        return surfaces.compactMap { $0.height(at: point) }.max()
    }
}

nonisolated extension LODLandBlock.Surface {
    func height(at point: SIMD2<Float>) -> Float? {
        var highest: Float?
        for start in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let first = corners[Int(indices[start])]
            let along = corners[Int(indices[start + 1])] - first
            let across = corners[Int(indices[start + 2])] - first
            let area = along.x * across.y - along.y * across.x
            guard area != 0 else { continue }
            let offset = SIMD2(point.x - first.x, point.y - first.y)
            let onAlong = (offset.x * across.y - offset.y * across.x) / area
            let onAcross = (along.x * offset.y - along.y * offset.x) / area
            guard onAlong >= 0, onAcross >= 0, onAlong + onAcross <= 1 else { continue }
            let height = first.z + along.z * onAlong + across.z * onAcross
            highest = max(highest ?? height, height)
        }
        return highest
    }
}
