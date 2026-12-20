// The game's bound for scene graph culling: a centre and a radius.
// See docs/skyrim/rendering/actor-culling.md.

public import simd

nonisolated public struct BoundingSphere: Equatable, Sendable {
    public let center: SIMD3<Float>
    public let radius: Float

    public init(center: SIMD3<Float>, radius: Float) {
        self.center = center
        self.radius = radius
    }

    /// The smallest sphere that holds both.
    public func merged(with other: Self) -> Self {
        let offset = other.center - center
        let distance = simd_length(offset)
        if distance + other.radius <= radius {
            return self
        }
        if distance + radius <= other.radius {
            return other
        }
        let mergedRadius = (distance + radius + other.radius) * 0.5
        return Self(
            center: center + offset * ((mergedRadius - radius) / distance),
            radius: mergedRadius
        )
    }

    /// The sphere under an affine transform. The radius takes the largest axis scale, so
    /// a squashed transform still holds the whole sphere.
    public func transformed(by matrix: float4x4) -> Self {
        let moved = matrix * SIMD4(center, 1)
        return Self(
            center: SIMD3(moved.x, moved.y, moved.z),
            radius: radius * Self.largestScale(of: matrix)
        )
    }

    /// The box around the sphere, for the box tests the draw passes run.
    public var box: ModelBounds {
        ModelBounds(min: center - radius, max: center + radius)
    }

    static func largestScale(of matrix: float4x4) -> Float {
        func length(_ column: SIMD4<Float>) -> Float {
            simd_length(SIMD3(column.x, column.y, column.z))
        }
        return max(length(matrix.columns.0), length(matrix.columns.1), length(matrix.columns.2))
    }
}
