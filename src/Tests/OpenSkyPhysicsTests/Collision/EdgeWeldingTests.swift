// The edge between two triangles of a mesh, and the round edge of a box.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

/// docs/skyrim/formats/nif-collision.md#welding
struct EdgeWeldingTests {
    /// Faces up. Its first edge runs along x at y = 0, and the triangle lies at positive y.
    private static let triangle = CollisionTriangle(
        first: SIMD3(-10, 0, 0), second: SIMD3(10, 0, 0), third: SIMD3(0, 20, 0)
    )
    private static let up = SIMD3<Float>(0, 0, 1)

    private static func welding(_ first: UInt16) -> NIFTriangleWelding {
        NIFTriangleWelding(rawValue: first | 31 << 5 | 31 << 10)
    }

    /// A ball of radius 5 whose centre is `core`, touching the first edge at the origin.
    private static func answer(
        _ number: UInt16, core: SIMD3<Float>, centre: SIMD3<Float>? = nil
    ) -> EdgeWelding.Answer {
        EdgeWelding.answer(
            to: EdgeWelding.Touch(
                surface: .zero, core: core, radius: 5, normal: simd_normalize(core),
                centre: centre ?? core
            ),
            on: triangle, face: up, welding: welding(number)
        )
    }

    @Test func aFlatEdgeGivesTheNormalOfTheTriangle() {
        #expect(
            Self.answer(15, core: SIMD3(0, -3, 3)) == .turned(normal: Self.up, depth: 2)
        )
        #expect(Self.answer(5, core: SIMD3(0, -3, 3)) == .turned(normal: Self.up, depth: 2))
    }

    @Test func anOutwardEdgeLimitsTheLean() {
        #expect(Self.answer(20, core: SIMD3(0, -3, 3)) == .unchanged, "45 of 60 degrees")
        guard case let .turned(normal, _) = Self.answer(17, core: SIMD3(0, -3, 3)) else {
            Issue.record("a lean of 45 degrees passes a limit of 24")
            return
        }
        let limit = Float.pi * 24 / 180
        #expect(simd_distance(normal, SIMD3(0, -sinf(limit), cosf(limit))) < 1e-5)
    }

    @Test func anEdgeWithoutANeighbourChangesNothing() {
        #expect(Self.answer(31, core: SIMD3(0, -3, 3)) == .unchanged)
    }

    @Test func aBodyBehindTheNewNormalIsDropped() {
        #expect(Self.answer(15, core: SIMD3(0, -3, 1), centre: SIMD3(0, 0, -4)) == .dropped)
    }

    /// A floor of two triangles, one a little higher, as rounded vertices leave it.
    private static func floor(welded: Bool) -> StaticCollisionShape {
        let vertices: [SIMD3<Float>] = [
            SIMD3(-100, -100, 0), SIMD3(100, -100, 0), SIMD3(0, 0, 0),
            SIMD3(-100, 0, 0.2), SIMD3(100, 0, 0.2), SIMD3(0, 100, 0.2)
        ]
        var shape = StaticCollisionShape(
            reference: FormID(1), transform: matrix_identity_float4x4,
            geometry: .triangleSoup(vertices: vertices, indices: [0, 1, 2, 3, 4, 5]),
            bounds: ModelBounds(min: SIMD3(-100, -100, 0), max: SIMD3(100, 100, 0.2))
        )
        if welded {
            let flat = NIFTriangleWelding(rawValue: 15 | 15 << 5 | 15 << 10)
            shape.welding = [flat, flat]
        }
        return shape
    }

    /// A character that walks over the seam is only pushed up.
    @Test func aCharacterDoesNotCatchOnAWeldedSeam() {
        let collider = CapsuleWorldCollider(capsule: PlayerCapsule.standard)
        let feet = SIMD3<Float>(0, -14, 0)
        let free = collider.contacts(
            at: feet, motion: SIMD3(0, 1, 0), shapes: [Self.floor(welded: false)]
        )
        let welded = collider.contacts(
            at: feet, motion: SIMD3(0, 1, 0), shapes: [Self.floor(welded: true)]
        )
        #expect(!welded.isEmpty)
        #expect(welded.allSatisfy { $0.normal.z > 0.999 })
        #expect(free.allSatisfy { $0.depth.isFinite })
    }

    @Test func aLooseBallOnAWeldedSeamIsPushedStraightUp() {
        let triangle = DynamicSurfaceTriangle(
            Self.triangle, orientation: .winding, welding: Self.welding(15)
        )
        let hit = triangle?.surface(of: SIMD3(0, -3, 3), radius: 5, recovery: 1)
        #expect(hit?.penetration?.normal == Self.up)
        #expect(hit?.isEdge == true)
    }

    @Test func everyLeafKeepsTheValuesOfItsTriangles() {
        var vertices: [SIMD3<Float>] = []
        for step in 0 ..< 200 {
            let x = Float(step) * 10
            vertices += [SIMD3(x, 0, 0), SIMD3(x + 10, 0, 0), SIMD3(x, 10, 0)]
        }
        let result = StaticCollisionShape.partitions(
            for: .triangleSoup(vertices: vertices, indices: Array(0 ..< 600)),
            welding: (0 ..< 200).map { NIFTriangleWelding(rawValue: $0) }
        )
        #expect(result.partitions.count > 1)
        for partition in result.partitions {
            guard case let .triangleSoup(_, indices) = partition.geometry else { continue }
            let numbers = stride(from: 0, to: indices.count, by: 3).map { UInt16(indices[$0] / 3) }
            #expect(partition.welding.map(\.rawValue) == numbers)
        }
    }

    /// docs/skyrim/formats/nif-collision.md#convex-radius
    @Test func aBoxTouchesWithItsStoredCornersAndTheConvexRadius() throws {
        let box = NIFCollisionShape(
            transform: matrix_identity_float4x4, geometry: .box(halfExtents: SIMD3(10, 8, 6)),
            convexRadius: 2
        )
        let samples = try #require(
            DynamicSurfaceSamples(core: box, placedBy: MatrixMath.scale(uniform: 2))
        )
        #expect(samples.radius == 4)
        #expect(samples.points.count == 8)
        #expect(samples.points.map(\.x).max() == 16)
        let sharp = NIFCollisionShape(transform: box.transform, geometry: box.geometry)
        #expect(DynamicSurfaceSamples(core: sharp, placedBy: box.transform) == nil)
    }
}
