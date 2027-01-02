// The points a body touches triangles with. The game measures from the stored shape and takes the
// convex radius off, so the grown shape has round edges and corners.
// See docs/skyrim/formats/nif-collision.md#convex-radius.

import OpenSkyFormatsMesh
import simd

nonisolated struct DynamicSurfaceSamples: Equatable, Sendable {
    /// In the frame of the body's centre of mass.
    let points: [SIMD3<Float>]
    let radius: Float

    init(of volume: DynamicCollisionVolume) {
        points = volume.contactSamples(
            position: .zero, orientation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        )
        radius = volume.skinRadius
    }

    /// Nil for a shape without a convex radius, whose surface is the stored one.
    init?(core shape: NIFCollisionShape, placedBy matrix: float4x4) {
        guard shape.convexRadius > 0 else { return nil }
        let core: [SIMD3<Float>]
        switch shape.geometry {
        case let .box(halfExtents):
            let inner = halfExtents - SIMD3(repeating: shape.convexRadius)
            guard inner.min() >= 0 else { return nil }
            core = CollisionBox.vertices(inner)
        case .convexVertices:
            core = shape.storedPoints
        case .triangleSoup, .sphere, .capsule:
            return nil
        }
        guard !core.isEmpty else { return nil }
        points = core.map { DynamicCollisionMath.transform($0, by: matrix) }
        radius = shape.convexRadius * DynamicCollisionMath.maximumScale(of: matrix)
    }
}
