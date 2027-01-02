// Solids around a point: the test of the use key's pick for a camera inside a shape.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import simd
import Testing

struct ShapeAroundPointTests {
    private static let centre = SIMD3<Float>(100, 0, 0)
    private static let corners: [SIMD3<Float>] = [
        SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 10, 0), SIMD3(0, 0, 10)
    ]
    private static let faces: [UInt32] = [0, 1, 2, 0, 3, 1, 0, 2, 3, 1, 3, 2]

    private static func placed(_ geometry: NIFCollisionGeometry) throws -> StaticCollisionShape {
        try #require(StaticCollisionShape.placed(
            reference: FormID(5), transform: MatrixMath.translation(centre), geometry: geometry,
            layer: 1
        ).first)
    }

    @Test func aBoxGivesItsNearestFace() throws {
        let box = try Self.placed(.box(halfExtents: SIMD3(20, 30, 40)))
        let inside = Self.centre + SIMD3(1, -25, 0)
        #expect(box.holds(inside))
        #expect(!box.holds(Self.centre + SIMD3(21, 0, 0)))
        #expect(box.surfacePoint(around: inside) == Self.centre + SIMD3(1, -30, 0))
        #expect(box.surfacePoint(around: Self.centre + SIMD3(18, 0, 0))
            == Self.centre + SIMD3(20, 0, 0))
        #expect(box.surfacePoint(around: Self.centre + SIMD3(0, 0, 39))
            == Self.centre + SIMD3(0, 0, 40))
    }

    @Test func aSphereGivesThePointStraightOut() throws {
        let ball = try Self.placed(.sphere(radius: 10))
        #expect(ball.holds(Self.centre + SIMD3(0, 5, 0)))
        #expect(!ball.holds(Self.centre + SIMD3(8, 8, 0)))
        #expect(ball.surfacePoint(around: Self.centre + SIMD3(0, 5, 0))
            == Self.centre + SIMD3(0, 10, 0))
        #expect(ball.surfacePoint(around: Self.centre) != nil)
    }

    @Test func aHullHoldsAPointButGivesNoSurface() throws {
        let hull = try Self.placed(.convexVertices(
            vertices: Self.corners, hullIndices: Self.faces
        ))
        #expect(hull.holds(Self.centre + SIMD3(1, 1, 1)))
        #expect(!hull.holds(Self.centre + SIMD3(6, 6, 6)))
        #expect(hull.surfacePoint(around: Self.centre + SIMD3(1, 1, 1)) == nil)
    }

    @Test func aFlatHullAMeshAndACapsuleHoldNothing() throws {
        let flat = try Self.placed(.convexVertices(
            vertices: Array(Self.corners.prefix(3)), hullIndices: [0, 1, 2]
        ))
        #expect(!flat.holds(Self.centre + SIMD3(1, 1, 0)))
        let mesh = try Self.placed(.triangleSoup(vertices: Self.corners, indices: Self.faces))
        #expect(!mesh.holds(Self.centre + SIMD3(1, 1, 1)))
        let post = try Self.placed(
            .capsule(first: .zero, second: SIMD3(0, 0, 10), radius: 5)
        )
        #expect(!post.holds(Self.centre))
    }
}
