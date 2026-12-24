// Walkable surface probe for bounded capsule step offset. Vertical faces are
// excluded by slope; triangle winding is treated two-sided for collision.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import simd

/// A surface the capsule can step up onto: its height and its material, so a step onto
/// a wooden stair sounds like one.
nonisolated public struct CapsuleStepSupport: Equatable, Sendable {
    public let height: Float
    public let material: FormID?

    public init(height: Float, material: FormID?) {
        self.height = height
        self.material = material
    }
}

nonisolated extension CapsuleWorldCollider {
    public func stepSupport(
        at position: SIMD2<Float>,
        minimumHeight: Float,
        maximumHeight: Float,
        query: CandidateQuery
    ) -> CapsuleStepSupport? {
        let epsilon: Float = 0.01
        let bounds = ModelBounds(
            min: SIMD3(position.x - epsilon, position.y - epsilon, minimumHeight),
            max: SIMD3(position.x + epsilon, position.y + epsilon, maximumHeight)
        )
        return query(bounds)
            .compactMap { shape in
                // One mesh can hold a floor and a roof above it, so the window applies to
                // each surface, not to the shape's highest one.
                shape.walkableSupportHeight(
                    at: position, within: (minimumHeight - epsilon) ... (maximumHeight + epsilon)
                ).map {
                    CapsuleStepSupport(height: $0, material: shape.material)
                }
            }
            .max { $0.height < $1.height }
    }
}

nonisolated extension StaticCollisionShape {
    fileprivate func walkableSupportHeight(
        at position: SIMD2<Float>, within window: ClosedRange<Float>
    ) -> Float? {
        let surfaces: (vertices: [SIMD3<Float>], indices: [UInt32])
        // A face counts whichever way it faces, so a solid's underside would pass as a
        // floor under it; a solid offers only its top.
        let isSolid: Bool
        switch geometry {
        case let .triangleSoup(vertices, indices):
            surfaces = (vertices, indices)
            isSolid = false
        case let .convexVertices(vertices, hullIndices):
            surfaces = (vertices, hullIndices)
            isSolid = true
        case let .box(halfExtents):
            surfaces = (
                CollisionBox.vertices(halfExtents),
                CollisionBox.indices
            )
            isSolid = true
        case .sphere, .capsule:
            return nil
        }
        let faceWindow = isSolid ? -Float.infinity ... Float.infinity : window
        var result: Float?
        for offset in stride(
            from: 0,
            to: surfaces.indices.count - surfaces.indices.count % 3,
            by: 3
        ) {
            let first = transformed(surfaces.vertices[Int(surfaces.indices[offset])])
            let second = transformed(surfaces.vertices[Int(surfaces.indices[offset + 1])])
            let third = transformed(surfaces.vertices[Int(surfaces.indices[offset + 2])])
            guard
                let height = Self.walkableTriangleHeight(
                    at: position,
                    first: first,
                    second: second,
                    third: third
                ), faceWindow.contains(height) else { continue }
            result = max(result ?? height, height)
        }
        return result.flatMap { window.contains($0) ? $0 : nil }
    }

    private func transformed(_ point: SIMD3<Float>) -> SIMD3<Float> {
        let value = transform * SIMD4<Float>(point, 1)
        return SIMD3(value.x, value.y, value.z)
    }

    fileprivate static func walkableTriangleHeight(
        at point: SIMD2<Float>,
        first: SIMD3<Float>,
        second: SIMD3<Float>,
        third: SIMD3<Float>
    ) -> Float? {
        let normal = simd_cross(second - first, third - first)
        let length = simd_length(normal)
        guard length > Float.ulpOfOne else { return nil }
        let minimumUp = cosf(MatrixMath.radians(fromDegrees: PhysicsStep.maximumSlopeDegrees))
        guard abs(normal.z / length) >= minimumUp else { return nil }

        let edgeA = SIMD2<Float>(second.x - first.x, second.y - first.y)
        let edgeB = SIMD2<Float>(third.x - first.x, third.y - first.y)
        let relative = point - SIMD2<Float>(first.x, first.y)
        let determinant = edgeA.x * edgeB.y - edgeA.y * edgeB.x
        guard abs(determinant) > Float.ulpOfOne else { return nil }
        let firstWeight = (relative.x * edgeB.y - relative.y * edgeB.x) / determinant
        let secondWeight = (edgeA.x * relative.y - edgeA.y * relative.x) / determinant
        let epsilon: Float = 1e-4
        guard
            firstWeight >= -epsilon,
            secondWeight >= -epsilon,
            firstWeight + secondWeight <= 1 + epsilon
        else { return nil }
        return first.z
            + firstWeight * (second.z - first.z)
            + secondWeight * (third.z - first.z)
    }
}
