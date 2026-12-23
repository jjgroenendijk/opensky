// A turned cube tested against placed collision shapes, exact for every shape kind.

public import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

nonisolated public struct OrientedCube: Equatable, Sendable {
    public let centre: SIMD3<Float>
    public let halfEdge: Float
    /// The turn round the upward axis, in radians.
    public let yaw: Float

    public init(centre: SIMD3<Float>, halfEdge: Float, yaw: Float) {
        self.centre = centre
        self.halfEdge = halfEdge
        self.yaw = yaw
    }

    public var bounds: ModelBounds {
        let flat = halfEdge * (abs(cos(yaw)) + abs(sin(yaw)))
        let reach = SIMD3(flat, flat, halfEdge)
        return ModelBounds(min: centre - reach, max: centre + reach)
    }

    /// Whether any part of `shape` lies in the cube.
    public func touches(_ shape: StaticCollisionShape) -> Bool {
        let toCube = { (point: SIMD3<Float>) in
            let world = shape.transform * SIMD4(point, 1)
            return local(SIMD3(world.x, world.y, world.z))
        }
        switch shape.geometry {
        case let .triangleSoup(vertices, indices):
            return Self.triangles(vertices.map(toCube), indices).contains(where: meets)
        case let .convexVertices(vertices, indices):
            return holds(vertices.map(toCube), indices)
        case let .box(half):
            return holds(CollisionBox.vertices(half).map(toCube), CollisionBox.indices)
        case let .sphere(radius):
            return gap(to: toCube(.zero)) <= radius * Self.scale(of: shape)
        case let .capsule(first, second, radius):
            return gap(from: toCube(first), to: toCube(second)) <= radius * Self.scale(of: shape)
        }
    }

    /// `point` in the cube's own frame.
    private func local(_ point: SIMD3<Float>) -> SIMD3<Float> {
        let offset = point - centre
        let (cosine, sine) = (cos(yaw), sin(yaw))
        return SIMD3(
            offset.x * cosine + offset.y * sine, offset.y * cosine - offset.x * sine, offset.z
        )
    }

    private static func scale(of shape: StaticCollisionShape) -> Float {
        let column = shape.transform.columns.0
        return simd_length(SIMD3(column.x, column.y, column.z))
    }

    private static func triangles(
        _ points: [SIMD3<Float>], _ indices: [UInt32]
    ) -> [[SIMD3<Float>]] {
        stride(from: 0, to: indices.count - indices.count % 3, by: 3).map { first in
            indices[first ..< first + 3].map { points[Int($0)] }
        }
    }

    /// A solid touches the cube with a face, or holds the whole cube inside it.
    private func holds(_ points: [SIMD3<Float>], _ indices: [UInt32]) -> Bool {
        let faces = Self.triangles(points, indices)
        guard !faces.isEmpty else { return false }
        if faces.contains(where: meets) {
            return true
        }
        let middle = points.reduce(.zero, +) / Float(points.count)
        return faces.allSatisfy { face in
            let normal = simd_cross(face[1] - face[0], face[2] - face[0])
            return simd_dot(normal, -face[0]) * simd_dot(normal, middle - face[0]) >= 0
        }
    }

    /// The separating axis test of a triangle in the cube's frame: the cube's three axes, the
    /// triangle's normal, and the nine crosses of their edges.
    private func meets(_ triangle: [SIMD3<Float>]) -> Bool {
        let units: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)]
        let edges = (0 ..< 3).map { triangle[($0 + 1) % 3] - triangle[$0] }
        let crosses = units.flatMap { unit in edges.map { simd_cross(unit, $0) } }
        return (units + [simd_cross(edges[0], edges[1])] + crosses).allSatisfy { axis in
            let along = triangle.map { simd_dot($0, axis) }
            let reach = halfEdge * (abs(axis.x) + abs(axis.y) + abs(axis.z))
            return (along.min() ?? 0) <= reach && (along.max() ?? 0) >= -reach
        }
    }

    /// How far a point in the cube's frame lies outside the cube.
    private func gap(to point: SIMD3<Float>) -> Float {
        simd_length(simd_max(abs(point) - halfEdge, .zero))
    }

    /// The smallest gap along a segment. The gap to a convex body has one low point on a line.
    private func gap(from first: SIMD3<Float>, to second: SIMD3<Float>) -> Float {
        var (low, high): (Float, Float) = (0, 1)
        for _ in 0 ..< 24 {
            let third = (high - low) / 3
            let left = gap(to: simd_mix(first, second, SIMD3(repeating: low + third)))
            let right = gap(to: simd_mix(first, second, SIMD3(repeating: high - third)))
            if left <= right {
                high -= third
            } else {
                low += third
            }
        }
        return gap(to: simd_mix(first, second, SIMD3(repeating: (low + high) / 2)))
    }
}
