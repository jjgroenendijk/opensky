// The static half of the dynamic narrowphase: how deep a world-space sphere sits
// inside one placed collision shape, and which way that shape's surface faces.
// See docs/opensky/physics/dynamic-narrowphase.md.

import OpenSkyFormatsMesh
import simd

/// How a triangle's plane normal becomes a surface normal. The surface decides,
/// not the body: some vanilla clutter has its decoded center of mass below every
/// collider vertex, so orienting toward the center fails.
nonisolated enum DynamicSurfaceOrientation: Sendable {
    /// Trust the winding the file carries. Vanilla wound its collision
    /// triangles front face outward, which the probe confirms over a whole
    /// interior's architecture and furniture: reading the winding straight took
    /// the farmhouse from half its clutter falling out of the world to none of
    /// it.
    case winding
    /// Orient away from a point known to be inside the shape. A box's vertices
    /// straddle its own origin and a convex hull's straddle its centroid, so
    /// for those two the interior point is exact — and their triangle
    /// connectivity is derived by this engine rather than authored, so unlike a
    /// soup they carry no winding worth trusting.
    case outward(from: SIMD3<Float>)

    /// The rule one placed shape's triangles are read under, in that shape's
    /// own local space.
    static func of(_ geometry: NIFCollisionGeometry) -> Self {
        switch geometry {
        case let .convexVertices(vertices, _):
            .outward(from: Self.centroid(of: vertices))
        case .box:
            .outward(from: .zero)
        case .triangleSoup, .sphere, .capsule:
            .winding
        }
    }

    /// The same rule expressed in world space, for the query that places a
    /// shape's triangles before testing them.
    func transformed(by matrix: float4x4) -> Self {
        switch self {
        case .winding:
            .winding
        case let .outward(interior):
            .outward(from: DynamicCollisionMath.transform(interior, by: matrix))
        }
    }

    /// Turns a triangle's raw winding normal into its surface normal.
    func oriented(_ normal: SIMD3<Float>, at vertex: SIMD3<Float>) -> SIMD3<Float> {
        guard case let .outward(interior) = self else { return normal }
        return simd_dot(normal, interior - vertex) > 0 ? -normal : normal
    }

    private static func centroid(of vertices: [SIMD3<Float>]) -> SIMD3<Float> {
        guard !vertices.isEmpty else { return .zero }
        return vertices.reduce(SIMD3<Float>.zero, +) / Float(vertices.count)
    }
}

nonisolated extension DynamicBodyContacts {
    /// How deep a world sphere sits inside one placed static shape.
    static func penetration(
        of point: SIMD3<Float>,
        radius: Float,
        shape: StaticCollisionShape
    ) -> DynamicPenetration? {
        let orientation = DynamicSurfaceOrientation.of(shape.geometry)
            .transformed(by: shape.transform)
        switch shape.geometry {
        case let .triangleSoup(vertices, indices),
             let .convexVertices(vertices, indices):
            return triangleSoupPenetration(
                of: point,
                radius: radius,
                soup: PlacedTriangleSoup(
                    vertices: vertices, indices: indices, transform: shape.transform
                ),
                orientation: orientation
            )
        case let .box(halfExtents):
            return triangleSoupPenetration(
                of: point,
                radius: radius,
                soup: PlacedTriangleSoup(
                    vertices: CollisionBox.vertices(halfExtents),
                    indices: CollisionBox.indices,
                    transform: shape.transform
                ),
                orientation: orientation
            )
        case let .sphere(shapeRadius):
            let scaled = shapeRadius * DynamicCollisionMath.maximumScale(of: shape.transform)
            let origin = DynamicCollisionMath.transform(.zero, by: shape.transform)
            return DynamicCollisionVolume
                .radial(first: origin, second: origin, radius: scaled)
                .penetration(of: point, radius: radius)
        case let .capsule(first, second, shapeRadius):
            let scaled = shapeRadius * DynamicCollisionMath.maximumScale(of: shape.transform)
            return DynamicCollisionVolume.radial(
                first: DynamicCollisionMath.transform(first, by: shape.transform),
                second: DynamicCollisionMath.transform(second, by: shape.transform),
                radius: scaled
            ).penetration(of: point, radius: radius)
        }
    }

    private static func triangleSoupPenetration(
        of point: SIMD3<Float>,
        radius: Float,
        soup: PlacedTriangleSoup,
        orientation: DynamicSurfaceOrientation
    ) -> DynamicPenetration? {
        let vertices = soup.vertices
        let indices = soup.indices
        var nearest: DynamicSurfaceHit?
        let end = indices.count - indices.count % 3
        let reach = LocalReach(
            point: point,
            slack: radius + recoveryDepth,
            transform: soup.transform
        )
        for offset in stride(from: 0, to: end, by: 3) {
            let first = Int(indices[offset])
            let second = Int(indices[offset + 1])
            let third = Int(indices[offset + 2])
            guard first < vertices.count, second < vertices.count, third < vertices.count else {
                continue
            }
            if let reach, !reach.mayTouch(vertices[first], vertices[second], vertices[third]) {
                continue
            }
            let triangle = CollisionTriangle(
                first: DynamicCollisionMath.transform(vertices[first], by: soup.transform),
                second: DynamicCollisionMath.transform(vertices[second], by: soup.transform),
                third: DynamicCollisionMath.transform(vertices[third], by: soup.transform)
            )
            guard
                let surface = DynamicSurfaceTriangle(triangle, orientation: orientation),
                let hit = surface.surface(
                    of: point,
                    radius: radius,
                    recovery: recoveryDepth,
                    nearerThan: nearest?.distance ?? .greatestFiniteMagnitude
                )
            else { continue }
            nearest = hit
        }
        return nearest?.penetration
    }
}

/// The query sphere's box in a shape's local space. Most triangles of a large
/// soup lie far away, so this rejects them before they are placed in the world.
nonisolated struct LocalReach {
    let lower: SIMD3<Float>
    let upper: SIMD3<Float>

    /// Nil where the placement does not invert; the caller then tests every triangle.
    init?(point: SIMD3<Float>, slack: Float, transform: float4x4) {
        let linear = float3x3(
            SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
            SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
            SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        )
        // |det| / |M|²_F never exceeds the smallest stretch, so the box holds for any scale.
        let frobenius = simd_length_squared(linear.columns.0)
            + simd_length_squared(linear.columns.1) + simd_length_squared(linear.columns.2)
        let stretch = abs(linear.determinant) / frobenius
        guard stretch > Float.ulpOfOne, abs(transform.determinant) > Float.ulpOfOne else {
            return nil
        }
        let local = DynamicCollisionMath.transform(point, by: transform.inverse)
        let reach = SIMD3<Float>(repeating: slack / stretch)
        guard local.isFiniteVector, reach.isFiniteVector else { return nil }
        lower = local - reach
        upper = local + reach
    }

    func mayTouch(_ first: SIMD3<Float>, _ second: SIMD3<Float>, _ third: SIMD3<Float>) -> Bool {
        let low = simd_min(simd_min(first, second), third)
        let high = simd_max(simd_max(first, second), third)
        return all(low .<= upper) && all(high .>= lower)
    }
}

/// One sample's answer from one triangle.
nonisolated struct DynamicSurfaceHit: Sendable {
    let distance: Float
    /// Nil for a sample the triangle does not touch; it still hides what lies behind it.
    var penetration: DynamicPenetration?
    /// Whether the nearest point is on the triangle's rim and not under the sample.
    var isEdge = false
}

/// One triangle with its bounds and oriented surface normal worked out in
/// advance. Hoisting this out of the per-sample loop is most of the measured
/// speedup.
nonisolated struct DynamicSurfaceTriangle: Sendable {
    let triangle: CollisionTriangle
    /// The surface normal, already facing the way the shape's own rule says.
    let normal: SIMD3<Float>
    /// What the edges allow; nil for a shape without welding.
    let welding: NIFTriangleWelding?
    let lower: SIMD3<Float>
    let upper: SIMD3<Float>

    /// How much farther than the plane the nearest point is before it counts as on the rim.
    private static let edgeSlack: Float = 1e-3

    /// Nil for a degenerate triangle, which has no surface to speak of.
    init?(
        _ triangle: CollisionTriangle, orientation: DynamicSurfaceOrientation,
        welding: NIFTriangleWelding? = nil
    ) {
        let raw = simd_cross(
            triangle.second - triangle.first,
            triangle.third - triangle.first
        )
        guard simd_length_squared(raw) > Float.ulpOfOne else { return nil }
        self.triangle = triangle
        self.welding = welding
        normal = orientation.oriented(simd_normalize(raw), at: triangle.first)
        lower = simd_min(simd_min(triangle.first, triangle.second), triangle.third)
        upper = simd_max(simd_max(triangle.first, triangle.second), triangle.third)
    }

    /// How far one sample sits from this triangle, and how deep it touches. In front, the
    /// push goes from the nearest point to the sample, so a ball past the rim rolls off.
    /// - Parameter nearerThan: the best distance found so far, which skips a farther triangle.
    /// - Returns: nil when out of range or not nearest. A non-nil answer with no
    ///   penetration lets a near "outside" veto a far "deep inside".
    func surface(
        of point: SIMD3<Float>,
        radius: Float,
        recovery: Float,
        nearerThan best: Float = .greatestFiniteMagnitude
    ) -> DynamicSurfaceHit? {
        let slack = radius + recovery
        guard
            point.x >= lower.x - slack, point.x <= upper.x + slack,
            point.y >= lower.y - slack, point.y <= upper.y + slack,
            point.z >= lower.z - slack, point.z <= upper.z + slack
        else { return nil }
        let separation = simd_dot(normal, point - triangle.first)
        guard abs(separation) <= slack, abs(separation) < best else { return nil }
        let closest = CapsuleWorldCollider.closestPoint(on: triangle, to: point)
        // Distance to the triangle itself bounds the contact: past the recovery
        // depth the sample is nowhere near this piece of geometry, whatever the
        // infinite plane says.
        let distance = simd_distance(point, closest)
        let isEdge = distance > abs(separation) + Self.edgeSlack
        if separation > 0 {
            guard distance <= slack, distance < best else { return nil }
            guard distance < radius else { return DynamicSurfaceHit(distance: distance) }
            return DynamicSurfaceHit(
                distance: distance,
                penetration: isEdge
                    ? edgeTouch(of: point, radius: radius, at: closest, distance: distance)
                    : DynamicPenetration(normal: normal, depth: radius - distance),
                isEdge: isEdge
            )
        }
        // A sharp rim is as near to the face the sample is behind as to the one it is in front
        // of. The one in front knows the side, so the other counts as a little farther.
        let ranked = isEdge ? distance + Self.edgeSlack : distance
        guard distance <= slack, ranked < best else { return nil }
        return DynamicSurfaceHit(
            distance: ranked,
            penetration: DynamicPenetration(normal: normal, depth: radius - separation),
            isEdge: isEdge
        )
    }

    /// A sample past the rim is pushed away from the nearest point, as far as the welding of
    /// that edge lets the push lean. Nil when the sample is behind the edge's limit.
    private func edgeTouch(
        of point: SIMD3<Float>, radius: Float, at closest: SIMD3<Float>, distance: Float
    ) -> DynamicPenetration? {
        let free = DynamicPenetration(
            normal: (point - closest) / distance, depth: radius - distance
        )
        guard let welding else { return free }
        let touch = EdgeWelding.Touch(
            surface: closest, core: point, radius: radius, normal: free.normal, centre: point
        )
        switch EdgeWelding.answer(
            to: touch, on: triangle, face: normal, welding: welding
        ) {
        case .unchanged: return free
        case let .turned(normal, depth): return DynamicPenetration(normal: normal, depth: depth)
        case .dropped: return nil
        }
    }
}
