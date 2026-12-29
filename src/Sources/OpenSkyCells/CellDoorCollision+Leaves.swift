// Which leaf of a door or graph object is at a point, and where that leaf is.

import OpenSkyFormatsCore
import OpenSkyPhysics
public import simd

nonisolated extension CellDoorCollision {
    /// Where the leaf at `index` is, from where the build placed the object.
    public func pose(ofLeaf index: Int, leafDeltas: [float4x4]?) -> float4x4 {
        guard let deltas = leafDeltas, deltas.indices.contains(index) else { return placement }
        return placement * deltas[index]
    }

    /// The leaf whose shapes are nearest `point`. Nil when a fixed shape is nearer.
    public func leaf(near point: SIMD3<Float>, leafDeltas: [float4x4]?) -> Int? {
        let still = fixed.map { Self.distance(from: $0.bounds, to: point) }.min() ?? .infinity
        let nearest = leaves.indices.map { index in
            let move = pose(ofLeaf: index, leafDeltas: leafDeltas)
            let local = move.inverse * SIMD4(point, 1)
            let built = placement * local
            let place = SIMD3(built.x, built.y, built.z)
            return (
                index,
                leaves[index].map { Self.distance(from: $0.bounds, to: place) }.min() ?? .infinity
            )
        }.min { $0.1 < $1.1 }
        guard let nearest, nearest.1 < still else { return nil }
        return nearest.0
    }

    private static func distance(from bounds: ModelBounds, to point: SIMD3<Float>) -> Float {
        simd_distance(point, simd_clamp(point, bounds.min, bounds.max))
    }
}
