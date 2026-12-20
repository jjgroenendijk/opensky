// The local map's fog drawn as a grid of vertices: 16 by 16 per loaded exterior cell, or
// 32 by 32 over an interior's bounds. Each vertex fades by the seen squares that touch
// it, so the fog edge is smooth. See docs/skyrim/ui/local-map.md#fog.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd

nonisolated enum LocalMapFogMesh {
    static let interiorVertices = 32
    /// More cells than this on a side are left at the edge, as the loaded grid is 5.
    static let maximumCells = 9

    static func grid(
        _ fog: LocalMapFogState, camera: LocalMapCamera, interior: FormID?
    ) -> LocalMapFogGrid {
        if let interior {
            return interiorGrid(fog, camera: camera, interior: interior)
        }
        let size = LocalMapFogState.unitSize
        let low = (camera.minimum / size).rounded(.down)
        var high = ((camera.maximum - 1) / size).rounded(.down)
        high = simd_min(high, low + Float(maximumCells - 1))
        let cells = simd_max(high - low + 1, SIMD2(repeating: 1))
        let side = LocalMapFogState.side
        let columns = Int(cells.x) * side + 1
        let rows = Int(cells.y) * side + 1
        let origin = low * size
        let step = LocalMapFogState.squareSize
        var alphas = [UInt8](repeating: 0, count: columns * rows)
        for row in 0 ..< rows {
            for column in 0 ..< columns {
                let vertex = origin + SIMD2(Float(column), Float(row)) * step
                let seen = touching(vertex, half: step / 2).filter {
                    fog.isSeen(at: $0, interior: nil)
                }.count
                alphas[row * columns + column] = LocalMapFogGrid.alpha(seen: seen)
            }
        }
        return LocalMapFogGrid(
            origin: origin, spacing: SIMD2(repeating: step), columns: columns, rows: rows,
            alphas: alphas
        )
    }

    private static func interiorGrid(
        _ fog: LocalMapFogState, camera: LocalMapCamera, interior: FormID
    ) -> LocalMapFogGrid {
        let count = interiorVertices
        let spacing = simd_max(
            (camera.maximum - camera.minimum) / Float(count - 1), SIMD2(repeating: 1)
        )
        let half = LocalMapFogState.squareSize / 2
        var alphas = [UInt8](repeating: 0, count: count * count)
        for row in 0 ..< count {
            for column in 0 ..< count {
                let vertex = camera.minimum + SIMD2(Float(column), Float(row)) * spacing
                let seen = touching(vertex, half: half).filter {
                    fog.isSeen(at: $0, interior: interior)
                }.count
                alphas[row * count + column] = LocalMapFogGrid.alpha(seen: seen)
            }
        }
        return LocalMapFogGrid(
            origin: camera.minimum, spacing: spacing, columns: count, rows: count,
            alphas: alphas
        )
    }

    /// A point inside each of the 4 squares around a vertex.
    private static func touching(_ vertex: SIMD2<Float>, half: Float) -> [SIMD2<Float>] {
        [
            vertex + SIMD2(-half, -half), vertex + SIMD2(half, -half),
            vertex + SIMD2(-half, half), vertex + SIMD2(half, half)
        ]
    }
}
